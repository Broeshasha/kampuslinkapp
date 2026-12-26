import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/learning/learning_providers.dart' show optionSeedProvider, quizRepositoryProvider;
import '../../data/learning/option_order.dart';
import '../../data/learning/quiz_repository.dart';
import '../../ui/fhemt/core/core_loop.dart';
import 'fhemt_frame.dart';
import '../cases/report_sheet.dart' show reportPlayedItem;
import '../../core/errors/failure_mapper.dart';
import '../../ui/states.dart';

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
  late final String _seed = ref.read(optionSeedProvider);

  void _retry() => setState(() {
    _load = null;
    didChangeDependencies();
  });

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
              return LoadingView(onRetry: _retry);
            }
            if (snap.hasError) {
              // polish 5: a failed local read shows words + Try again
              return ErrorView(failure: mapError(snap.error!), onRetry: _retry);
            }
            final found = snap.data;
            if (found == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _home());
              return const SizedBox.shrink();
            }
            final q = found.question;
            // shown shuffled; the answer goes out with the source's index
            final order = optionOrder(q.id, _seed, q.options.length, options: q.options);
            return QuizGameView(
              mode: GameMode.daily5,
              autoAdvance: false,
              questions: [
                GameQuestion(
                  question: q.prompt,
                  options: [for (final i in order) q.options[i]],
                  correct: order.indexOf(q.correctIndex),
                  solution: q.explanation,
                  year: q.bacYear,
                  questionId: q.id,
                  lessonId: found.lessonId,
                ),
              ],
              onAnswer: (_, choice) {
                // time up = no answer to send
                if (choice >= 0) {
                  ref.read(quizRepositoryProvider).answer(found.lessonId, q, order[choice]);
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
