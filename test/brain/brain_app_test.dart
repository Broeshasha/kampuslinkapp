// Brain V1 stage 1 wired into the app (lib/data/brain): switch off = no
// change, the one-time move from boxes, the collector, FSRS reviews, the
// missed-skill rule, the uploader, the backup rev rule, offline.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/brain/bac_cap.dart';
import 'package:kampuslink/brain/box_migration.dart';
import 'package:kampuslink/brain/card_memory_pack.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/data/brain/brain_backup.dart';
import 'package:kampuslink/data/brain/brain_config.dart';
import 'package:kampuslink/data/brain/brain_service.dart';
import 'package:kampuslink/data/brain/brain_uploader.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Module 3013 stored as V2 (-3013): lesson 21 with cards 101 (skill A),
/// 102 (skill A), 103 (skill B), 104 (no skill) and questions 201 (skill A,
/// difficulty 2), 202 (no skill). Lesson 22: card 105 (skill A).
Future<void> seed(AppDatabase db) async {
  const m = -3013;
  for (final l in [21, 22]) {
    await db.into(db.lessons).insert(LessonsCompanion.insert(id: Value(l), moduleId: m, i18nJson: '{}'));
  }
  for (final (id, lesson) in [(101, 21), (102, 21), (103, 21), (104, 21), (105, 22)]) {
    await db.into(db.cards).insert(CardsCompanion.insert(id: Value(id), lessonId: lesson, moduleId: m, i18nJson: '{}'));
  }
  for (final id in [201, 202]) {
    await db
        .into(db.questions)
        .insert(
          QuestionsCompanion.insert(id: Value(id), lessonId: 21, moduleId: m, kind: 'mcq', correctIndex: 0, i18nJson: '{}'),
        );
  }
  await db
      .into(db.keyValues)
      .insert(
        KeyValuesCompanion.insert(
          name: 'meta:21',
          value: jsonEncode({
            'c': {
              '101': {'skill_id': 'A', 'ref': 'c-101'},
              '102': {'skill_id': 'A'},
              '103': {'skill_id': 'B'},
            },
            'q': {
              '201': {'skill_id': 'A', 'difficulty': 2, 'expected_time_s': 20, 'ref': 'q-201'},
            },
          }),
        ),
      );
  await db
      .into(db.keyValues)
      .insert(
        KeyValuesCompanion.insert(
          name: 'meta:22',
          value: jsonEncode({
            'c': {
              '105': {'skill_id': 'A'},
            },
          }),
        ),
      );
}

QuizQuestion q(int id) => QuizQuestion(
  id: id,
  kind: 'mcq',
  correctIndex: 0,
  prompt: 'p',
  options: const ['a', 'b'],
  explanation: '',
  language: 'en',
);

class Clock {
  DateTime now = DateTime(2026, 12, 17, 10);
  DateTime call() => now;
}

void main() {
  late AppDatabase db;
  late Clock clock;
  late OutboxRepository outbox;
  late bool on;
  late bool online;
  late Brain brain;
  late ProgressRepository progress;
  late QuizRepository quiz;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    clock = Clock();
    on = false;
    online = true;
    outbox = OutboxRepository(db, now: clock.call);
    brain = Brain(db, enabled: () => on, online: () => online, now: clock.call);
    progress = ProgressRepository(db, outbox, now: clock.call, brain: brain);
    quiz = QuizRepository(db, outbox, progress, now: clock.call, brain: brain);
    await seed(db);
  });
  tearDown(() => db.close());

  Future<List<BrainEventRow>> events() => db.select(db.brainEvents).get();
  Future<CardProgressRow?> cp(int id) =>
      (db.select(db.cardProgress)..where((t) => t.cardId.equals(id))).getSingleOrNull();

  group('switch off = no change', () {
    test('a card review is the old Leitner step, no brain rows', () async {
      await progress.reviewCard(101, correct: true);
      final p = await cp(101);
      expect(p!.box, 2);
      expect(p.dueAt, clock.now.add(const Duration(days: 1)));
      expect(await events(), isEmpty);
      expect(await db.select(db.brainCards).get(), isEmpty);
      final ops = await db.select(db.outbox).get();
      expect(ops.map((o) => o.kind), ['review']);
      expect(jsonDecode(ops.single.payloadJson).keys.toSet(), {'card_id', 'correct', 'at'});
    });

    test('a wrong quiz answer still resets the whole lesson', () async {
      await quiz.answer(21, q(201), 1);
      final rows = await db.select(db.cardProgress).get();
      expect(rows.map((r) => r.cardId).toSet(), {101, 102, 103, 104});
      expect(rows.every((r) => r.box == 1 && r.dueAt == clock.now), isTrue);
      expect(await events(), isEmpty);
      expect(await db.select(db.keyValues).get().then((r) => r.where((x) => x.name.startsWith('brain:'))), isEmpty);
    });

    test('views, answers and migration do nothing', () async {
      await brain.view(lessonId: 21, moduleId: -3013);
      await brain.answers([const BrainAnswer(questionId: 201, correct: true, source: 'daily5')]);
      await db.into(db.cardProgress).insert(
        CardProgressCompanion.insert(cardId: const Value(101), lastReviewedAt: Value(clock.now)),
      );
      expect(await brain.ensureMigrated(), 0);
      expect(await events(), isEmpty);
      expect(await db.select(db.brainCards).get(), isEmpty);
    });

    test('uploader and backup make no call', () async {
      final prefs = await _prefs();
      var posts = 0, rpcs = 0;
      final up = BrainUploader(
        brain: brain,
        prefs: prefs,
        baseUrl: () => 'https://brain.example',
        token: () => 't',
        post: (u, h, b) async {
          posts++;
          return http.Response('{"ok":true}', 200);
        },
      );
      final backup = BrainBackup(
        brain: brain,
        prefs: prefs,
        rpc: () => (name, [p]) async {
          rpcs++;
          return {'ok': true};
        },
      );
      expect((await up.run(force: true)).status, 'off');
      expect((await backup.run(force: true)).status, 'off');
      expect(await backup.restoreOnce(), 'off');
      expect(posts + rpcs, 0);
    });

    test('the cached switch is per account and off by default', () async {
      final prefs = await _prefs();
      expect(readBrainConfig(prefs, 'u1').enabled, isFalse);
      final c = BrainConfig.fromAnswer({'ok': true, 'enabled': true, 'mode': 'testers'}, 'u1', clock.now);
      await prefs.setString(brainConfigKey, jsonEncode(c.toJson()));
      expect(readBrainConfig(prefs, 'u1').enabled, isTrue);
      expect(readBrainConfig(prefs, 'u1').mode, 'testers');
      expect(readBrainConfig(prefs, 'u2').enabled, isFalse); // another account
      expect(readBrainConfig(prefs, null).enabled, isFalse); // signed out
      expect(BrainConfig.fromAnswer({'ok': false, 'error': 'signed_out'}, 'u1', clock.now).enabled, isFalse);
    });
  });

  group('one-time move from the boxes', () {
    test('every reviewed card keeps its due date; never-reviewed cards wait', () async {
      final last = DateTime(2026, 12, 10, 8);
      final dues = {
        101: (1, DateTime(2026, 12, 10, 8, 10)),
        102: (3, DateTime(2026, 12, 13, 8)),
        103: (5, DateTime(2026, 12, 24, 8)),
        105: (2, DateTime(2026, 12, 11, 8)),
      };
      for (final e in dues.entries) {
        await db.into(db.cardProgress).insert(
          CardProgressCompanion.insert(
            cardId: Value(e.key),
            box: Value(e.value.$1),
            dueAt: Value(e.value.$2),
            lastReviewedAt: Value(last),
          ),
        );
      }
      // only touched by the old quiz reset: no review yet
      await db.into(db.cardProgress).insert(
        CardProgressCompanion.insert(cardId: const Value(104), dueAt: Value(clock.now)),
      );
      on = true;
      expect(await brain.ensureMigrated(), 4);
      expect(await brain.ensureMigrated(), 0); // once
      final rows = {for (final r in await db.select(db.brainCards).get()) r.cardId: r};
      expect(rows.keys.toSet(), {101, 102, 103, 105});
      for (final e in dues.entries) {
        expect(rows[e.key]!.due, brainDayOf(e.value.$2), reason: 'card ${e.key}');
        expect(rows[e.key]!.stability, boxStability[e.value.$1 - 1]);
        expect(rows[e.key]!.difficulty, 5.0);
        expect(rows[e.key]!.last, brainDayOf(last));
      }
      expect(rows[101]!.moduleId, 3013);
      expect(rows[101]!.skillId, 'A');
      expect(rows[103]!.skillId, 'B');
      // card_progress is not touched by the move
      expect((await cp(103))!.box, 5);
      expect((await cp(103))!.dueAt, dues[103]!.$2);
    });
  });

  group('collector + skill meter + FSRS (switch on)', () {
    setUp(() => on = true);

    test('a quiz answer: event with module, skill, time; Elo moves', () async {
      online = false;
      expect(await quiz.answer(21, q(201), 0, timeMs: 8400), isTrue);
      final e = (await events()).single;
      expect(e.kind, 'answer');
      expect(e.itemId, 201);
      expect(e.ref, 'q-201');
      expect(e.moduleId, 3013);
      expect(e.skillId, 'A');
      expect(e.difficulty, 2);
      expect(e.timeMs, 8400);
      expect(e.correct, isTrue);
      expect(e.offline, isTrue);
      expect(e.source, 'free');
      expect(e.tzMin, clock.now.timeZoneOffset.inMinutes);
      final skills = await brain.skillStates(3013);
      expect(skills['A']!.theta, closeTo(0.2, 1e-9)); // K 0.4 x (1 - 0.5)
      expect(skills['A']!.n, 1);
      expect(await brain.dirtyModules(), {3013});
      // the outbox op is the same as before
      final op = (await db.select(db.outbox).get()).single;
      expect(op.kind, 'answer');
      expect(jsonDecode(op.payloadJson).keys.toSet(), {'question_id', 'choice', 'at'});
    });

    test('time is capped at 10 minutes; no skill = event only; fair games count half', () async {
      await brain.answers([
        const BrainAnswer(questionId: 202, correct: true, timeMs: 3600000, source: 'daily5'),
        const BrainAnswer(questionId: 201, correct: true, source: 'night_battle'),
      ]);
      final ev = await events();
      expect(ev, hasLength(2));
      expect(ev.first.timeMs, timeCapMs);
      expect(ev.first.skillId, isNull);
      final a = (await brain.skillStates(3013))['A']!;
      expect(a.n, 0.5);
      expect(a.theta, closeTo(0.1, 1e-9));
      expect((await brain.skillStates(3013)).keys, ['A']);
    });

    test('a lesson view is an event', () async {
      await brain.view(lessonId: 21, moduleId: -3013);
      final e = (await events()).single;
      expect(e.kind, 'view');
      expect(e.itemId, 21);
      expect(e.moduleId, 3013);
    });

    test('a card review uses FSRS and writes a box back', () async {
      await progress.reviewCard(101, correct: true, source: 'reels');
      final today = brainDayOf(clock.now);
      final row = (await db.select(db.brainCards).get()).single;
      // first review, Good: S0 = w2 = 2.3065 -> 2 days
      expect(row.stability, closeTo(2.3065, 1e-9));
      expect(row.due, today + 2);
      expect(row.reps, 1);
      final p = await cp(101);
      expect(p!.box, boxFromInterval(2));
      expect(p.dueAt, brainDayStart(today + 2));
      expect(p.lastReviewedAt, clock.now);
      final op = (await db.select(db.outbox).get()).single;
      expect(op.kind, 'review');
      expect(jsonDecode(op.payloadJson), {'card_id': 101, 'correct': true, 'at': clock.now.toUtc().toIso8601String()});
      final e = (await events()).single;
      expect(e.kind, 'review');
      expect(e.source, 'reels');
      expect(e.skillId, 'A');
      // Again: due again later today, box 1
      await progress.reviewCard(101, correct: false);
      expect((await cp(101))!.box, 1);
      expect((await cp(101))!.dueAt, clock.now.add(brainAgainDelay));
    });

    test('a reviewed Leitner card moves on its first FSRS review', () async {
      await db.into(db.cardProgress).insert(
        CardProgressCompanion.insert(
          cardId: const Value(102),
          box: const Value(4),
          dueAt: Value(clock.now),
          lastReviewedAt: Value(clock.now.subtract(const Duration(days: 7))),
        ),
      );
      await progress.reviewCard(102, correct: true);
      final row = (await db.select(db.brainCards).get()).single;
      expect(row.reps, 4); // box 4 -> 3 reps before + this one
      expect(row.stability, greaterThan(7));
    });

    test('a wrong quiz answer: only the missed skill comes back tomorrow', () async {
      final today = brainDayOf(clock.now);
      Future<void> put(int id, int due, {int box = 4}) async {
        await db.into(db.brainCards).insert(
          BrainCardsCompanion.insert(
            cardId: Value(id),
            moduleId: 3013,
            skillId: Value(id == 103 ? 'B' : 'A'),
            stability: 7,
            difficulty: 5,
            due: due,
            last: today - 7,
          ),
        );
        await db.into(db.cardProgress).insert(
          CardProgressCompanion.insert(
            cardId: Value(id),
            box: Value(box),
            dueAt: Value(brainDayStart(due)),
            lastReviewedAt: Value(brainDayStart(today - 7)),
          ),
        );
      }

      await put(101, today + 9); // skill A, later: pulled
      await put(102, today + 1); // skill A, already tomorrow: kept
      await put(103, today + 9); // skill B: kept
      await put(105, today + 5); // skill A, other lesson: pulled too
      expect(await quiz.answer(21, q(201), 1), isFalse);
      final rows = {for (final r in await db.select(db.brainCards).get()) r.cardId: r};
      expect(rows[101]!.due, today + 1);
      expect(rows[102]!.due, today + 1);
      expect(rows[103]!.due, today + 9);
      expect(rows[105]!.due, today + 1);
      expect(rows[101]!.stability, 7); // S, D untouched
      expect((await cp(101))!.dueAt, brainDayStart(today + 1));
      expect((await cp(101))!.box, 4); // box kept
      expect((await cp(103))!.dueAt, brainDayStart(today + 9));
      expect(await cp(104), isNull); // no whole-lesson reset
    });
  });

  group('uploader', () {
    late SharedPreferences prefs;
    late List<String> bodies;
    late List<Map<String, String>> headers;
    late bool fail;
    late String url;

    BrainUploader uploader() => BrainUploader(
      brain: brain,
      prefs: prefs,
      baseUrl: () => url,
      token: () => 'tok',
      now: clock.call,
      post: (u, h, b) async {
        if (fail) throw http.ClientException('offline');
        expect(u.toString(), 'https://brain.example/v1/events');
        bodies.add(b);
        headers.add(h);
        final n = b.trim().split('\n').length;
        return http.Response(jsonEncode({'ok': true, 'accepted': n}), 200);
      },
    );

    setUp(() async {
      prefs = await _prefs();
      bodies = [];
      headers = [];
      fail = false;
      url = 'https://brain.example/';
      on = true;
      await brain.answers([
        for (var i = 0; i < 1200; i++) BrainAnswer(ref: 'x$i', correct: i.isEven, source: 'game'),
      ]);
    });

    test('batches of at most 500 lines, Bearer token, marked sent', () async {
      final r = await uploader().run();
      expect(r.status, 'ok');
      expect(r.sent, 1200);
      expect(bodies.map((b) => b.trim().split('\n').length), [500, 500, 200]);
      expect(headers.first['authorization'], 'Bearer tok');
      final line = jsonDecode(bodies.first.split('\n').first) as Map;
      expect(line['kind'], 'answer');
      expect(line['source'], 'game');
      expect(line['item'], 'x0'); // no question id: the ref is the item
      expect(line['hint_used'], isFalse);
      expect(line.containsKey('user_id'), isFalse);
      expect((await brain.eventCounts()).unsent, 0);
    });

    test('at most every 30 minutes, unless the app goes to the background', () async {
      expect((await uploader().run()).status, 'ok');
      await brain.answers([const BrainAnswer(ref: 'y', correct: true, source: 'game')]);
      clock.now = clock.now.add(const Duration(minutes: 10));
      expect((await uploader().run()).status, 'too_soon');
      expect((await uploader().run(force: true)).status, 'ok');
      await brain.answers([const BrainAnswer(ref: 'z', correct: true, source: 'game')]);
      clock.now = clock.now.add(const Duration(minutes: 31));
      expect((await uploader().run()).sent, 1);
    });

    test('an expired token is refreshed once', () async {
      var calls = 0;
      final up = BrainUploader(
        brain: brain,
        prefs: prefs,
        baseUrl: () => url,
        token: () => 'old',
        freshToken: () async => 'new',
        now: clock.call,
        post: (u, h, b) async {
          calls++;
          if (h['authorization'] == 'Bearer old') return http.Response('{"error":"auth"}', 401);
          return http.Response('{"ok":true,"accepted":1}', 200);
        },
      );
      final r = await up.run();
      expect(r.status, 'ok');
      expect(r.sent, 1200);
      expect(calls, 4); // 401, then 3 batches with the new token
    });

    test('a byte cap splits batches too', () {
      final rows = [
        for (var i = 0; i < 10; i++)
          BrainEventRow(
            id: i,
            kind: 'answer',
            source: 'free',
            atMs: 0,
            tzMin: 60,
            hintUsed: false,
            offline: false,
            uploaded: false,
          ),
      ];
      final one = utf8.encode('${jsonEncode(brainEventLine(rows.first))}\n').length;
      final b = brainBatches(rows, maxBytes: one * 3);
      expect(b.map((x) => x.ids.length), [3, 3, 3, 1]);
    });

    test('switch off or no address: nothing is sent, events stay', () async {
      url = '';
      expect((await uploader().run(force: true)).status, 'no_url');
      url = 'https://brain.example';
      on = false;
      expect((await uploader().run(force: true)).status, 'off');
      expect(bodies, isEmpty);
      expect((await brain.eventCounts()).unsent, 1200);
    });

    test('offline: events wait and go on the next run', () async {
      fail = true;
      expect((await uploader().run(force: true)).status, 'error');
      expect((await brain.eventCounts()).unsent, 1200);
      fail = false;
      expect((await uploader().run(force: true)).sent, 1200);
    });

    test('polish 4: each line has an eid "<install>.<row id>", the same on a retry', () async {
      final row = BrainEventRow(
        id: 42, kind: 'answer', source: 'free', atMs: 0, tzMin: 60,
        hintUsed: false, offline: false, uploaded: false,
      );
      expect(brainEventLine(row, install: 'abc123')['eid'], 'abc123.42');
      expect(brainEventLine(row).containsKey('eid'), isFalse);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final a = brainInstallId(prefs);
      expect(a, matches(RegExp(r'^[0-9a-f]{12}$')));
      expect(brainInstallId(prefs), a); // stable
      final b = brainBatches([row, row], install: a).single.body;
      expect('\n'.allMatches(b).length, 2);
      expect(b, contains('"eid":"$a.42"'));
    });

    test('polish 4: unsent events are never dropped by the row cap, unless the '
        'phone is nearly full (< 200 MB) or they are too old (60 days)', () async {
      // 1200 unsent rows; pretend the cap is reached by many old SENT rows
      expect((await brain.eventCounts()).unsent, 1200);
      expect(await brain.prune(freeBytes: 5 * 1024 * 1024 * 1024), 0);
      expect(await brain.prune(), 0); // free space unknown: keep
      expect((await brain.eventCounts()).unsent, 1200);
      clock.now = clock.now.add(const Duration(days: 61));
      expect(await brain.prune(), 1200); // never sendable any more (server: 45 days)
    });

    test('sent events are deleted after 30 days only', () async {
      await uploader().run(force: true);
      clock.now = clock.now.add(const Duration(days: 29));
      expect(await brain.prune(), 0);
      clock.now = clock.now.add(const Duration(days: 2));
      expect(await brain.prune(), 1200);
    });
  });

  group('backup', () {
    late SharedPreferences prefs;
    late List<Map<String, dynamic>> calls;
    late Map<String, dynamic> Function(List items) answer;

    BrainBackup backup() => BrainBackup(
      brain: brain,
      prefs: prefs,
      now: clock.call,
      rpc: () => (name, [p]) async {
        calls.add({'name': name, ...?p});
        if (name == 'brain_get_my_state') {
          return {
            'ok': true,
            'skills': [
              {
                'module_id': 3013,
                'rev': 7,
                'data': {
                  'v': 1,
                  's': {
                    'A': [1.2, 9, 1080],
                  },
                  'pl': {'x': 1},
                },
              },
            ],
            'cards': [
              {
                'module_id': 3013,
                'rev': 7,
                'format': 1,
                'cards': 1,
                'data': packCards([const FsrsCard(id: 101, s: 10, d: 4, due: 1090, last: 1080, reps: 3, lapses: 0)]),
              },
            ],
          };
        }
        return answer(p!['p_items'] as List);
      },
    );

    Map<String, dynamic> applied(List items) => {
      'ok': true,
      'results': [
        for (final i in items) {'kind': i['kind'], 'module_id': i['module_id'], 'status': 'applied'},
      ],
    };

    setUp(() async {
      prefs = await _prefs();
      calls = [];
      answer = applied;
      on = true;
    });

    test('rev goes up for every save; nothing changed = no call', () async {
      await brain.answers([const BrainAnswer(questionId: 201, correct: true, source: 'free')]);
      await progress.reviewCard(101, correct: true);
      expect((await backup().run()).status, 'ok');
      final items = calls.single['p_items'] as List;
      expect(items.map((i) => (i['kind'], i['module_id'], i['rev'])), [('skill', 3013, 1), ('cards', 3013, 1)]);
      expect(unpackCards(items[1]['data'] as String).single.id, 101);
      expect(items[1]['cards'], 1);
      expect(await brain.dirtyModules(), isEmpty);
      // twice a day at most
      await brain.answers([const BrainAnswer(questionId: 201, correct: false, source: 'free')]);
      expect((await backup().run()).status, 'too_soon');
      // background again soon after: the change waits on the phone
      expect((await backup().run(force: true)).status, 'too_soon');
      expect(await brain.dirtyModules(), {3013});
      // ... unless the student signs out (the phone is wiped)
      expect((await backup().run(leaving: true)).status, 'ok');
      await brain.answers([const BrainAnswer(questionId: 201, correct: true, source: 'free')]);
      clock.now = clock.now.add(brainBackupPauseGap);
      // background with a change, 3 hours later: sent, rev 3
      expect((await backup().run(force: true)).status, 'ok');
      expect((calls.last['p_items'] as List).map((i) => i['rev']).toSet(), {3});
      // background without a change: no call
      final before = calls.length;
      clock.now = clock.now.add(brainBackupPauseGap);
      expect((await backup().run(force: true)).status, 'nothing');
      expect(calls.length, before);
    });

    test("'off' / 'not_in_module' / 'too_big' are quiet", () async {
      await brain.answers([const BrainAnswer(questionId: 201, correct: true, source: 'free')]);
      answer = (_) => {'ok': false, 'error': 'off'};
      expect((await backup().run(force: true)).status, 'server_off');
      expect(await brain.dirtyModules(), {3013}); // kept for later
      answer = (items) => {
        'ok': true,
        'results': [
          for (final i in items) {'kind': i['kind'], 'module_id': i['module_id'], 'status': 'rejected', 'why': 'not_in_module'},
        ],
      };
      expect((await backup().run(force: true)).status, 'ok');
      expect(await brain.dirtyModules(), isEmpty);
      expect(await brain.rev(3013), 2); // a rev is never reused
    });

    test('restore once on an empty brain; the next save uses a higher rev', () async {
      expect(await backup().restoreOnce(), startsWith('ok'));
      expect(await backup().restoreOnce(), 'done_before');
      expect(calls.where((c) => c['name'] == 'brain_get_my_state'), hasLength(1));
      final a = (await brain.skillStates(3013))['A']!;
      expect(a.theta, 1.2);
      expect((await brain.skillStateJson(3013))!['pl'], {'x': 1}); // other keys kept
      final card = (await db.select(db.brainCards).get()).single;
      expect(card.due, 1090);
      expect((await cp(101))!.dueAt, brainDayStart(1090));
      expect(await brain.rev(3013), 7);
      await brain.answers([const BrainAnswer(questionId: 201, correct: true, source: 'free')]);
      await backup().run(force: true);
      expect((calls.last['p_items'] as List).first['rev'], 8);
    });
  });

  group('bac cap + spread (spec 3.2, advisor 17 Dec)', () {
    late int today;
    late int? bac;
    late Brain capped;

    setUp(() {
      on = true;
      today = brainDayOf(clock.now);
      bac = today + 60; // cap day = today + 46, outside the spread window
      capped = Brain(db, enabled: () => on, online: () => online, now: clock.call, bacDay: () => bac);
    });

    Future<void> putCard(int id, {required double s, required int due, required int last}) => db
        .into(db.brainCards)
        .insert(BrainCardsCompanion.insert(
          cardId: Value(id),
          moduleId: 3013,
          skillId: const Value('A'),
          stability: s,
          difficulty: 4,
          due: due,
          last: last,
          reps: const Value(6),
        ));

    test('a Good review never lands after bac - 14; spread by card id', () async {
      await putCard(101, s: 200, due: today, last: today - 200);
      final raw = Fsrs().review(
          FsrsCard(id: 101, s: 200, d: 4, due: today, last: today - 200, reps: 6, lapses: 0), Grade.good, today);
      expect(raw.card.due, greaterThan(today + 46));
      final r = await capped.reviewCard(101, correct: true, now: clock.now, timeMs: 12000);
      final row = (await db.select(db.brainCards).get()).single;
      expect(row.due, bacCapDue(101, raw.card.due, today, bac));
      expect(row.due, lessThanOrEqualTo(today + 46));
      expect(r.dueAt, brainDayStart(row.due));
    });

    test('no bac date: no cap (the old interval)', () async {
      bac = null;
      await putCard(101, s: 200, due: today, last: today - 200);
      await capped.reviewCard(101, correct: true, now: clock.now, timeMs: 12000);
      final raw = Fsrs().review(
          FsrsCard(id: 101, s: 200, d: 4, due: today, last: today - 200, reps: 6, lapses: 0), Grade.good, today);
      expect((await db.select(db.brainCards).get()).single.due, raw.card.due);
    });

    test('Again stays due today (the next session shows it)', () async {
      await putCard(101, s: 200, due: today, last: today - 200);
      final r = await capped.reviewCard(101, correct: false, now: clock.now);
      expect((await db.select(db.brainCards).get()).single.due, today);
      expect(r.box, 1);
    });

    test('a new or edited bac date re-caps the cards once; only earlier', () async {
      await putCard(101, s: 300, due: today + 300, last: today - 1);
      await putCard(102, s: 5, due: today + 5, last: today - 1);
      await db.into(db.cardProgress).insert(CardProgressCompanion.insert(cardId: const Value(101), box: const Value(5)));
      expect(await capped.recapForBac(), 1);
      final rows = {for (final r in await db.select(db.brainCards).get()) r.cardId: r.due};
      expect(rows[101], bacCapDue(101, today + 300, today, bac));
      expect(rows[102], today + 5);
      expect((await cp(101))!.dueAt, brainDayStart(rows[101]!));
      expect(await capped.recapForBac(), 0); // same bac day: nothing
      bac = bac! + 30; // a later date: cards stay until their next review
      expect(await capped.recapForBac(), 0);
      expect((await db.select(db.brainCards).get()).firstWhere((r) => r.cardId == 101).due, rows[101]);
    });

    test('switch off: no re-cap', () async {
      on = false;
      await putCard(101, s: 300, due: today + 300, last: today - 1);
      expect(await capped.recapForBac(), 0);
      expect((await db.select(db.brainCards).get()).single.due, today + 300);
    });
  });
}

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}
