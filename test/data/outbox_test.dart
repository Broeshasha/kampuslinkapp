import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/errors/app_failure.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/sync/outbox_sync.dart';

class FakeClock {
  DateTime now = DateTime(2026, 10, 19, 12);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late OutboxRepository outbox;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock();
    outbox = OutboxRepository(db, now: clock.call);
  });
  tearDown(() => db.close());

  test('reading_position keeps only the newest op per lesson', () async {
    await outbox.enqueue('reading_position', {
      'lesson_id': 1,
      'block_id': 'a',
    }, replaceKey: 'reading_position:1');
    await outbox.enqueue('reading_position', {
      'lesson_id': 1,
      'block_id': 'b',
    }, replaceKey: 'reading_position:1');
    await outbox.enqueue('review', {'card_id': 5, 'correct': true});
    final rows = await outbox.due();
    expect(rows, hasLength(2));
    expect(rows.first.kind, 'reading_position');
    expect(jsonDecode(rows.first.payloadJson)['block_id'], 'b');
  });

  test(
    'flush sends oldest first and clears applied/duplicate/rejected',
    () async {
      for (var i = 0; i < 3; i++) {
        await outbox.enqueue('review', {'card_id': i, 'correct': true});
      }
      List<Map<String, Object?>>? sent;
      final sync = OutboxSync(outbox, (ops) async {
        sent = ops;
        return [
          {'op_id': ops[0]['op_id'], 'status': 'applied'},
          {'op_id': ops[1]['op_id'], 'status': 'duplicate'},
          {
            'op_id': ops[2]['op_id'],
            'status': 'rejected',
            'message': 'card_not_available',
          },
        ];
      });
      final result = await sync.flush();
      expect(result.ok, isTrue);
      expect(result.sent, 3);
      expect((sent!.first['payload'] as Map)['card_id'], 0);
      expect(await outbox.due(), isEmpty);
    },
  );

  test('a network error keeps every op and pauses: nothing lost', () async {
    await outbox.enqueue('study_time', {'seconds': 60});
    final sync = OutboxSync(
      outbox,
      (ops) async => throw TimeoutException('no network'),
    );
    final result = await sync.flush();
    expect(result.failure, isA<OfflineFailure>());
    expect(await outbox.due(), isEmpty);
    clock.advance(const Duration(seconds: 6));
    final rows = await outbox.due();
    expect(rows, hasLength(1));
    // B09: being offline is not a failed attempt (no growing back-off).
    expect(rows.single.attempts, 0);
  });

  test('B09: strict order - a waiting op holds back newer ones', () async {
    final first = await outbox.enqueue('answer', {'question_id': 1});
    await outbox.markFailed([first], 'server');
    await outbox.enqueue('review', {'card_id': 2});
    expect(await outbox.due(), isEmpty);
    await outbox.resetBackoff();
    final rows = await outbox.due();
    expect([for (final r in rows) r.kind], ['answer', 'review']);
  });

  test('polish 4: a stuck op is set aside after 6 tries; newer ops still go; '
      'the stuck one is kept and retried later', () async {
    final stuck = await outbox.enqueue('answer', {'question_id': 1});
    for (var i = 0; i < outboxAsideAfter; i++) {
      await outbox.markFailed([stuck], 'no_result');
    }
    await outbox.enqueue('review', {'card_id': 2});
    final now = await outbox.due();
    expect([for (final r in now) r.kind], ['review']);
    // kept, never lost: once its wait is over it goes again
    clock.advance(const Duration(minutes: 16));
    expect([for (final r in await outbox.due()) r.kind], ['answer', 'review']);
    // 5 tries only: still strict order (normal back-off)
    final other = await outbox.enqueue('lesson_done', {'lesson_id': 3});
    for (var i = 0; i < outboxAsideAfter - 1; i++) {
      await outbox.markFailed([other], 'no_result');
    }
    await outbox.enqueue('review', {'card_id': 4});
    final kinds = [for (final r in await outbox.due()) r.kind];
    expect(kinds.contains('lesson_done'), isFalse);
    expect(kinds.where((k) => k == 'review').length, 1); // card 4 waits behind it
  });

  test('B09: offline work carries the moment it happened', () async {
    final progress = ProgressRepository(db, outbox, now: clock.call);
    await progress.reviewCard(9, correct: true);
    await progress.logStudySeconds(120);
    await progress.completeLesson(4, score: 50);
    for (final op in await outbox.due()) {
      final payload = jsonDecode(op.payloadJson) as Map;
      expect(
        DateTime.parse('${payload['at']}'),
        clock.now.toUtc(),
        reason: op.kind,
      );
    }
  });

  test('ops the server did not answer are retried later', () async {
    await outbox.enqueue('review', {'card_id': 1, 'correct': false});
    final sync = OutboxSync(outbox, (ops) async => <dynamic>[]);
    final result = await sync.flush();
    expect(result.sent, 0);
    expect(await outbox.due(), isEmpty);
    clock.advance(const Duration(seconds: 6));
    expect(await outbox.due(), hasLength(1));
  });

  test('a review updates the card locally and queues one op', () async {
    final progress = ProgressRepository(db, outbox, now: clock.call);
    await progress.reviewCard(9, correct: true);
    final p = await (db.select(
      db.cardProgress,
    )..where((t) => t.cardId.equals(9))).getSingle();
    expect(p.box, 2);
    expect(p.dueAt, clock.now.add(const Duration(days: 1)));
    final ops = await outbox.due();
    expect(ops.single.kind, 'review');
  });

  test('study time adds up per day and queues ops', () async {
    final progress = ProgressRepository(db, outbox, now: clock.call);
    await progress.logStudySeconds(60);
    await progress.logStudySeconds(1200);
    final day = await db.select(db.studyDays).getSingle();
    expect(day.seconds, 960);
    expect(await outbox.due(), hasLength(2));
  });

  group('study minutes: one waiting op per day', () {
    int secondsOf(Iterable<OutboxRow> rows) => rows.fold(
      0,
      (sum, r) => sum + (jsonDecode(r.payloadJson)['seconds'] as num).toInt(),
    );

    test('several pages = one op with the sum, the last moment', () async {
      final progress = ProgressRepository(db, outbox, now: clock.call);
      for (final s in [120, 40, 300]) {
        await progress.logStudySeconds(s);
        clock.advance(const Duration(minutes: 5));
      }
      final rows = await outbox.due();
      expect(rows, hasLength(1));
      expect(secondsOf(rows), 460);
      expect((await db.select(db.studyDays).getSingle()).seconds, 460);
    });

    test('never more than 900 s in one op, never two days in one op', () async {
      await outbox.addStudySeconds(800);
      await outbox.addStudySeconds(200);
      clock.advance(const Duration(days: 1));
      await outbox.addStudySeconds(50);
      final rows = await outbox.due();
      expect([for (final r in rows) jsonDecode(r.payloadJson)['seconds']], [800, 200, 50]);
    });

    test('minutes added while a batch is on its way are a new op', () async {
      await outbox.addStudySeconds(100);
      final sent = <int>[];
      final sync = OutboxSync(outbox, (ops) async {
        if (sent.isEmpty) await outbox.addStudySeconds(30);
        sent.add((ops.single['payload'] as Map)['seconds'] as int);
        return [
          {'op_id': ops.single['op_id'], 'status': 'applied'},
        ];
      });
      expect((await sync.flush()).ok, isTrue);
      expect(sent, [100, 30]);
      expect(await outbox.due(), isEmpty);
    });

    test('killed after sending: the same op goes again, unchanged', () async {
      final server = <String, int>{}; // op id -> seconds, like client_ops
      Future<List<dynamic>> apply(List<Map<String, Object?>> ops) async => [
        for (final o in ops)
          {
            'op_id': o['op_id'],
            'status': server.containsKey(o['op_id']) ? 'duplicate' : 'applied',
            'x': server.putIfAbsent('${o['op_id']}', () => (o['payload'] as Map)['seconds'] as int),
          },
      ];
      await outbox.addStudySeconds(100);
      // the server stored it, the answer never arrived
      await OutboxSync(outbox, (ops) async {
        await apply(ops);
        throw TimeoutException('killed');
      }).flush();
      // the app starts again and the student studies on
      final again = OutboxRepository(db, now: clock.call);
      await again.addStudySeconds(60);
      clock.advance(const Duration(minutes: 1));
      expect((await OutboxSync(again, apply).flush()).ok, isTrue);
      expect(server.values.toList(), [100, 60]);
      expect(await again.due(), isEmpty);
    });
  });
}
