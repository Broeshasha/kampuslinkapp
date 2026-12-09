import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/learning/learning_providers.dart' show quizRepositoryProvider;
import '../../data/learning/quiz_repository.dart';
import '../../ui/fhemt/core/core_loop.dart';
import 'fhemt_frame.dart';
import '../cases/report_sheet.dart' show reportPlayedItem;

/// A comeback push's question ("N of 10 got this wrong. Do you know it?"):
/// one question, the normal answer (saved + queued like any lesson quiz),
/// the solution, then Home. Not on this phone -> Home at once.
class QuestionPage extends ConsumerStatefulWidget {
  const QuestionPage({super.key, required this.questionId});

  final int questionId;

  @override
  ConsumerState<QuestionPage> createState() => _QuestionPageState();
}

class _QuestionPageState extends ConsumerState<QuestionPage> {
  Future<({int lessonId, QuizQuestion question})?>? _load;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= ref
        .read(quizRepositoryProvider)
        .questionById(
          widget.questionId,
          Localizations.localeOf(context).languageCode,
        );
  }

  void _home() => context.go('/home');

  @override
  Widget build(BuildContext context) => FhemtFrame(
    phone: true,
    child: Scaffold(
      body: SafeArea(
        child: FutureBuilder<({int lessonId, QuizQuestion question})?>(
          future: _load,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final found = snap.data;
            if (found == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _home());
              return const SizedBox.shrink();
            }
            final q = found.question;
            return QuizGameView(
              mode: GameMode.daily5,
              autoAdvance: false,
              questions: [
                GameQuestion(
                  question: q.prompt,
                  options: q.options,
                  correct: q.correctIndex,
                  solution: q.explanation,
                  year: q.bacYear,
                  questionId: q.id,
                  lessonId: found.lessonId,
                ),
              ],
              onAnswer: (_, choice) {
                // time up = no answer to send
                if (choice >= 0) {
                  ref.read(quizRepositoryProvider).answer(found.lessonId, q, choice);
                }
              },
              onAnswers: (_, _) => _home(),
              onReport: (g) => reportPlayedItem(
                context,
                ref,
                questionId: g.questionId,
                lessonId: g.lessonId,
              ),
            );
          },
        ),
      ),
    ),
  );
}
