import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/active_time.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/sync/server_merge.dart';
import 'package:kampuslink/features/profile/guest_save.dart';

/// Profile «Minutes studied» showed 0 next to 4 lessons done (build 15).
void main() {
  test('a 1 s timer that fires a bit early still counts every second', () {
    final flushed = <int>[];
    final counter = ActiveTimeCounter(onFlush: flushed.add, flushEvery: 300);
    final start = DateTime(2026, 12, 5, 18);
    counter.touch(start);
    // 120 ticks, each 999 ms apart (Duration.inSeconds made each one 0)
    for (var i = 0; i <= 120; i++) {
      final at = start.add(Duration(milliseconds: 999 * i));
      counter.touch(at);
      counter.tick(at);
    }
    counter.flush();
    expect(flushed.fold<int>(0, (a, b) => a + b), greaterThanOrEqualTo(119));
  });

  group('study time comes back from the server (reinstall / new phone)', () {
    late AppDatabase db;
    late ServerMerge merge;
    late ProgressRepository progress;
    final now = DateTime(2026, 12, 5, 18);

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      merge = ServerMerge(db, now: () => now);
      progress = ProgressRepository(
        db,
        OutboxRepository(db, now: () => now),
        now: () => now,
      );
    });
    tearDown(() => db.close());

    Future<Map<String, int>> days() async => {
      for (final r in await db.select(db.studyDays).get()) r.day: r.seconds,
    };

    test('an empty phone gets the server days', () async {
      await merge.merge(
        const ServerProgress(
          studyDays: [
            {'day': '2026-12-03', 'active_seconds': 900},
            {'day': '2026-12-04', 'active_seconds': 300},
          ],
        ),
      );
      expect(await days(), {'2026-12-03': 900, '2026-12-04': 300});
    });

    test('the bigger side wins per day (unsent seconds are kept)', () async {
      await progress.logStudySeconds(600); // today, not sent yet
      await merge.merge(
        const ServerProgress(
          studyDays: [
            {'day': '2026-12-05', 'active_seconds': 120},
            {'day': '2026-12-01', 'active_seconds': 60},
          ],
        ),
      );
      expect(await days(), {'2026-12-05': 600, '2026-12-01': 60});
    });
  });

  test('guest «Save your progress» waits for real progress', () {
    expect(
      hasProgressToSave(lessonsDone: 0, studySeconds: 0, xp: 0, streak: 0),
      isFalse,
    );
    expect(
      hasProgressToSave(lessonsDone: 1, studySeconds: 0, xp: 0, streak: 0),
      isTrue,
    );
    expect(
      hasProgressToSave(lessonsDone: 0, studySeconds: 90, xp: 0, streak: 0),
      isTrue,
    );
  });
}
