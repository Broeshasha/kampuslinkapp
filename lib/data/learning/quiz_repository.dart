import 'dart:convert';

import 'package:drift/drift.dart';

import '../brain/brain_service.dart';
import '../clips/clip_counts.dart';
import '../db/app_database.dart';
import '../lessons/figures.dart';
import '../lessons/lesson_content.dart';
import '../sync/outbox_repository.dart';
import 'bac_source.dart';
import 'feed_repository.dart' show dayKey;
import 'progress_repository.dart';

/// One question in one language.
class QuizQuestion {
  const QuizQuestion({
    required this.id,
    required this.kind,
    required this.correctIndex,
    required this.prompt,
    required this.options,
    required this.explanation,
    required this.language,
    this.figure,
    this.optionFigures = const [],
    this.bacYear,
  });

  final int id;
  final String kind;
  final int correctIndex;
  final String prompt;
  final List<String> options;
  final String explanation;
  final String language;

  /// WP16 B: optional diagram, and one per option (null = none).
  final Map<String, dynamic>? figure;
  final List<Map<String, dynamic>?> optionFigures;

  /// B17: year of the real bac this question comes from (📜 badge), or null.
  final int? bacYear;
}

String _quizKey(int lessonId) => 'quiz:$lessonId';

/// Lesson quizzes, offline: every answer is saved on the phone at once
/// (an interrupted quiz resumes at the first unanswered question) and
/// queued for the server. A wrong answer brings the lesson's cards back
/// into the feed, like the server's submit_answer().
class QuizRepository {
  QuizRepository(
    this._db,
    this._outbox,
    this._progress, {
    DateTime Function()? now,
    this.brain,
    this.clips,
  }) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final ProgressRepository _progress;
  final DateTime Function() _now;

  /// Brain V1 (off = not used at all): the answer event + Elo, and the
  /// missed-skill rule instead of the whole-lesson reset.
  final Brain? brain;

  /// Lesson clips: per-clip totals (null or no clip seen = nothing).
  final ClipCounts Function()? clips;

  Future<int> questionCount(int lessonId) async {
    final rows = await (_db.select(
      _db.questions,
    )..where((t) => t.lessonId.equals(lessonId))).get();
    return rows.length;
  }

  Future<List<QuizQuestion>> questions(int lessonId, String wanted) async {
    final rows =
        await (_db.select(_db.questions)
              ..where((t) => t.lessonId.equals(lessonId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.position),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    final metaRow = await (_db.select(
      _db.keyValues,
    )..where((t) => t.name.equals('meta:$lessonId'))).getSingleOrNull();
    var meta = const <String, dynamic>{};
    if (metaRow != null) {
      try {
        final v = jsonDecode(metaRow.value);
        final qs = v is Map ? v['q'] : null;
        if (qs is Map) meta = qs.cast<String, dynamic>();
      } on FormatException {
        meta = const {};
      }
    }
    final out = <QuizQuestion>[];
    for (final q in rows) {
      Map<String, dynamic> i18n;
      try {
        final v = jsonDecode(q.i18nJson);
        i18n = v is Map ? v.cast<String, dynamic>() : const {};
      } on FormatException {
        i18n = const {};
      }
      final lang = pickLanguage(i18n.keys, wanted);
      final t = i18n[lang];
      final m = t is Map
          ? t.cast<String, dynamic>()
          : const <String, dynamic>{};
      final options = m['options'];
      final shared = meta['${q.id}'];
      final sharedMap = shared is Map ? shared : const <String, dynamic>{};
      final optionCount = options is List ? options.length : 0;
      out.add(
        QuizQuestion(
          id: q.id,
          kind: q.kind,
          correctIndex: q.correctIndex,
          prompt: '${m['prompt'] ?? ''}',
          options: options is List
              ? [for (final o in options) '$o']
              : const <String>[],
          explanation: '${m['explanation'] ?? ''}',
          language: lang,
          figure: pickFigure(text: m, shared: sharedMap['figure']),
          optionFigures: pickOptionFigures(
            text: m,
            shared: sharedMap['option_figures'],
            count: optionCount,
          ),
          bacYear: bacYearOf(sharedMap['source']),
        ),
      );
    }
    return out;
  }

  /// One question by its server id (comeback push), if its lesson is on
  /// this phone; null otherwise (the app then just opens Home).
  Future<({int lessonId, QuizQuestion question})?> questionById(
    int questionId,
    String wanted,
  ) async {
    final row = await (_db.select(
      _db.questions,
    )..where((t) => t.id.equals(questionId))).getSingleOrNull();
    if (row == null) return null;
    final all = await questions(row.lessonId, wanted);
    for (final q in all) {
      if (q.id == questionId && q.options.length >= 2) {
        return (lessonId: row.lessonId, question: q);
      }
    }
    return null;
  }

  /// question id -> chosen option, for the quiz in progress.
  Future<Map<int, int>> savedAnswers(int lessonId) async {
    final row = await (_db.select(
      _db.keyValues,
    )..where((t) => t.name.equals(_quizKey(lessonId)))).getSingleOrNull();
    if (row == null) return {};
    try {
      final v = jsonDecode(row.value);
      if (v is! Map) return {};
      return {
        for (final e in v.entries)
          if (int.tryParse('${e.key}') != null && e.value is num)
            int.parse('${e.key}'): (e.value as num).toInt(),
      };
    } on FormatException {
      return {};
    }
  }

  /// Saves the answer locally + queues it. Returns true when correct.
  /// [timeMs] / [source]: for the brain only (ignored while it is off).
  Future<bool> answer(
    int lessonId,
    QuizQuestion question,
    int choice, {
    int? timeMs,
    String source = BrainSource.free,
  }) async {
    final b = brain;
    final brainOn = b != null && b.on;
    final correct = await _db.transaction(() async {
        final answers = await savedAnswers(lessonId);
        answers[question.id] = choice;
        await _db
            .into(_db.keyValues)
            .insertOnConflictUpdate(
              KeyValuesCompanion(
                name: Value(_quizKey(lessonId)),
                value: Value(
                  jsonEncode({
                    for (final e in answers.entries) '${e.key}': e.value,
                  }),
                ),
              ),
            );
        await _outbox.enqueue('answer', {
          'question_id': question.id,
          'choice': choice,
          'at': _now().toUtc().toIso8601String(),
        });
        // MOT-1: answers today for Today's Mission (phone only).
        final missionKey = 'mot_answers:${dayKey(_now())}';
        final soFar = await (_db.select(
          _db.keyValues,
        )..where((t) => t.name.equals(missionKey))).getSingleOrNull();
        await _db
            .into(_db.keyValues)
            .insertOnConflictUpdate(
              KeyValuesCompanion(
                name: Value(missionKey),
                value: Value('${(int.tryParse(soFar?.value ?? '') ?? 0) + 1}'),
              ),
            );
        final correct = choice == question.correctIndex;
        // Brain on: only the missed skill's cards come back (spec 4.3, in
        // brain.answer below), not the whole lesson.
        if (!correct && !brainOn) {
          final now = _now();
          final cards = await (_db.select(
            _db.cards,
          )..where((t) => t.lessonId.equals(lessonId))).get();
          for (final c in cards) {
            await _db
                .into(_db.cardProgress)
                .insertOnConflictUpdate(
                  CardProgressCompanion(
                    cardId: Value(c.id),
                    box: const Value(1),
                    dueAt: Value(now),
                  ),
                );
          }
        }
        return correct;
      });
    await _countForClips(lessonId, question.id, correct);
    if (b != null && brainOn) {
      // after the answer is saved: never delays or breaks the quiz
      await b.answer(
        BrainAnswer(
          questionId: question.id,
          correct: correct,
          timeMs: timeMs,
          source: source,
        ),
        quiz: true,
      );
    }
    return correct;
  }

  /// The clip totals know questions by their name in the lesson file
  /// ("q_001"), kept on the phone for Content V2 lessons only.
  Future<void> _countForClips(int lessonId, int questionId, bool correct) async {
    try {
      final c = clips?.call();
      if (c == null || !c.hasSeen(lessonId)) return;
      final row = await (_db.select(
        _db.keyValues,
      )..where((t) => t.name.equals('meta:$lessonId'))).getSingleOrNull();
      if (jsonDecode(row?.value ?? 'null') case {'q': final Map q}) {
        if (q['$questionId'] case {'ref': final String ref}) c.answered(lessonId, ref, right: correct);
      }
    } catch (_) {} // a counter never breaks the quiz
  }

  /// Quiz finished: lesson done with its score (0-100), progress cleared.
  Future<void> finish(int lessonId, int score) async {
    try {
      clips?.call().finished(lessonId);
    } catch (_) {}
    await _progress.completeLesson(lessonId, score: score);
    await (_db.delete(
      _db.keyValues,
    )..where((t) => t.name.equals(_quizKey(lessonId)))).go();
  }
}
