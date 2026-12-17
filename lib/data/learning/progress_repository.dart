import 'package:drift/drift.dart';

import '../../core/analytics/analytics.dart';
import '../brain/brain_service.dart';
import '../db/app_database.dart';
import '../sync/outbox_repository.dart';
import 'leitner.dart';

String _dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Local-first progress (MASTER_PLAN 7.6): the phone updates its own tables
/// immediately (works offline) AND queues the op for the server, atomically.
class ProgressRepository {
  ProgressRepository(
    this._db,
    this._outbox, {
    DateTime Function()? now,
    this.brain,
  }) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final DateTime Function() _now;

  /// Brain V1: when its switch is on, FSRS decides box + due instead of
  /// Leitner. Off (or null): exactly the old path below.
  final Brain? brain;

  Future<void> reviewCard(
    int cardId, {
    required bool correct,
    int? timeMs,
    String source = BrainSource.free,
  }) {
    final b = brain;
    if (b != null && b.on) {
      return _reviewWithBrain(b, cardId, correct, timeMs, source);
    }
    return _db.transaction(() async {
        final now = _now();
        final current = await (_db.select(
          _db.cardProgress,
        )..where((t) => t.cardId.equals(cardId))).getSingleOrNull();
        final next = leitnerNext(
          box: current?.box ?? 1,
          correct: correct,
          now: now,
        );
        await _db
            .into(_db.cardProgress)
            .insertOnConflictUpdate(
              CardProgressCompanion(
                cardId: Value(cardId),
                box: Value(next.box),
                dueAt: Value(next.dueAt),
                lastReviewedAt: Value(now),
              ),
            );
        await _outbox.enqueue('review', {
          'card_id': cardId,
          'correct': correct,
          // B09: when it happened (offline work keeps its real day).
          'at': _now().toUtc().toIso8601String(),
        });
      });
  }

  /// Brain on: FSRS (spec 3) writes the box number back (spec 4.2) so
  /// learn_card_progress stays valid; the 'review' op is the SAME as before.
  /// One instant for last_reviewed_at and 'at', so the server's copy is
  /// never "newer" than the phone's and the merge keeps the FSRS due date.
  Future<void> _reviewWithBrain(
    Brain b,
    int cardId,
    bool correct,
    int? timeMs,
    String source,
  ) => _db.transaction(() async {
    final now = _now();
    final next = await b.reviewCard(
      cardId,
      correct: correct,
      now: now,
      timeMs: timeMs,
      source: source,
    );
    await _db
        .into(_db.cardProgress)
        .insertOnConflictUpdate(
          CardProgressCompanion(
            cardId: Value(cardId),
            box: Value(next.box),
            dueAt: Value(next.dueAt),
            lastReviewedAt: Value(now),
          ),
        );
    await _outbox.enqueue('review', {
      'card_id': cardId,
      'correct': correct,
      'at': now.toUtc().toIso8601String(),
    });
  });

  Future<void> completeLesson(int lessonId, {int? score}) => _db.transaction(
    () async {
      // B08: a second, weaker try never lowers the best score.
      final old = (await (_db.select(
        _db.lessonProgress,
      )..where((t) => t.lessonId.equals(lessonId))).getSingleOrNull())?.score;
      final best = old == null || (score != null && score > old) ? score : old;
      await _db
          .into(_db.lessonProgress)
          .insertOnConflictUpdate(
            LessonProgressCompanion(
              lessonId: Value(lessonId),
              completed: const Value(true),
              score: Value(best),
              completedAt: Value(_now()),
            ),
          );
      await _outbox.enqueue('lesson_done', {
        'lesson_id': lessonId,
        'score': score,
        'at': _now().toUtc().toIso8601String(),
      });
      final moduleId = (await (_db.select(
        _db.lessons,
      )..where((t) => t.id.equals(lessonId))).getSingleOrNull())?.moduleId;
      Analytics.log('lesson_complete', {'module': ?moduleId});
    },
  );

  /// Latest position wins; only the newest op per lesson stays queued.
  Future<void> saveReadingPosition(
    int lessonId,
    String blockId,
    double progress,
  ) => _db.transaction(() async {
    final now = _now();
    final p = progress.clamp(0.0, 1.0).toDouble();
    await _db
        .into(_db.readingPositions)
        .insertOnConflictUpdate(
          ReadingPositionsCompanion(
            lessonId: Value(lessonId),
            blockId: Value(blockId),
            progress: Value(p),
            updatedAt: Value(now),
          ),
        );
    await _outbox.enqueue('reading_position', {
      'lesson_id': lessonId,
      'block_id': blockId,
      'progress': p,
      'at': now.toUtc().toIso8601String(),
    }, replaceKey: 'reading_position:$lessonId');
  });

  /// Active study time (max 900 s per call, like the server).
  Future<void> logStudySeconds(int seconds) async {
    if (seconds <= 0) return;
    final capped = seconds > 900 ? 900 : seconds;
    final day = _dayKey(_now());
    await _db.transaction(() async {
      final row = await (_db.select(
        _db.studyDays,
      )..where((t) => t.day.equals(day))).getSingleOrNull();
      await _db
          .into(_db.studyDays)
          .insertOnConflictUpdate(
            StudyDaysCompanion(
              day: Value(day),
              seconds: Value((row?.seconds ?? 0) + capped),
            ),
          );
      // B09: never a replace key (each minute counts); the day travels too.
      await _outbox.enqueue('study_time', {
        'seconds': capped,
        'at': _now().toUtc().toIso8601String(),
      });
    });
  }
}
