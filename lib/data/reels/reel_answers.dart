import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../brain/brain_providers.dart' show brainProvider;
import '../brain/brain_service.dart';
import '../db/app_database.dart';
import '../learning/progress_repository.dart';
import '../providers.dart';
import '../sync/outbox_repository.dart';
import 'reel.dart';

/// What the student did on a reel, kept on the phone so a reel answered
/// once shows its answer when the student scrolls back (or comes back
/// later the same day): question -> chosen option; flash card -> 1 knew
/// it / 0 again.
///
/// Sending reuses the app's existing paths, nothing new on the server:
/// - a question: the same 'answer' outbox op as the lesson quiz
///   (question_id + choice + at);
/// - a flash card: ProgressRepository.reviewCard (Leitner box + 'review').
class ReelAnswers {
  ReelAnswers(
    this._db,
    this._outbox,
    this._progress, {
    DateTime Function()? now,
    this.brain,
  }) : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final OutboxRepository _outbox;
  final ProgressRepository _progress;
  final DateTime Function() _now;

  /// Brain V1 (no-op while its switch is off).
  final Brain? brain;

  static const key = 'reels_answers';

  /// Kept small: the newest answers only.
  static const keep = 300;

  Future<Map<String, int>> saved() async {
    final row = await (_db.select(
      _db.keyValues,
    )..where((t) => t.name.equals(key))).getSingleOrNull();
    if (row == null) return {};
    try {
      final v = jsonDecode(row.value);
      if (v is! Map) return {};
      return {
        for (final e in v.entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> _remember(String id, int value) async {
    final all = await saved();
    all.remove(id);
    all[id] = value; // insertion order = newest last
    final trimmed = all.length > keep
        ? Map.fromEntries(all.entries.skip(all.length - keep))
        : all;
    await _db
        .into(_db.keyValues)
        .insertOnConflictUpdate(
          KeyValuesCompanion(
            name: const Value(key),
            value: Value(jsonEncode(trimmed)),
          ),
        );
  }

  /// Saves the choice + queues the normal 'answer' op. Returns true when
  /// right. A second answer to the same reel is ignored (first one counts).
  Future<bool> answerQuestion(QuestionReel q, int choice) async {
    var first = false;
    final right = await _db.transaction(() async {
      final right = choice == q.correct;
      if ((await saved()).containsKey(q.id)) return right;
      first = true;
      await _remember(q.id, choice);
      await _outbox.enqueue('answer', {
        'question_id': q.questionId,
        'choice': choice,
        'at': _now().toUtc().toIso8601String(),
      });
      return right;
    });
    final b = brain;
    if (first && b != null && b.on) {
      await b.answer(
        BrainAnswer(
          questionId: q.questionId,
          correct: right,
          source: BrainSource.reels,
        ),
      );
    }
    return right;
  }

  /// «I knew it» / «Again»: the card's normal review + remembered here.
  Future<void> reviewCard(FlashReel c, {required bool knewIt}) async {
    if ((await saved()).containsKey(c.id)) return;
    await _remember(c.id, knewIt ? 1 : 0);
    await _progress.reviewCard(
      c.cardId,
      correct: knewIt,
      source: BrainSource.reels,
    );
  }
}

final reelAnswersProvider = Provider<ReelAnswers>(
  (ref) => ReelAnswers(
    ref.watch(appDatabaseProvider),
    ref.watch(outboxRepositoryProvider),
    ref.watch(progressRepositoryProvider),
    brain: ref.watch(brainProvider),
  ),
);
