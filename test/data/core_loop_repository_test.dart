import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';

Map<String, Object?> _q(int i, {int? qid, List<int>? order}) => {
  'id': 'q:$i',
  'subject': 'svt',
  'correct': 1,
  'ar': {
    'prompt': 'سؤال $i',
    'options': ['أ', 'ب', 'ج'],
    'solution': 'حل',
  },
  'en': {
    'prompt': 'Question $i',
    'options': ['a', 'b', 'c'],
    'solution': 'sol',
  },
  'question_id': ?qid,
  'option_order': ?order,
  'lesson_id': 7,
};

class _MapCache implements CoreLoopCache {
  final files = <String, String>{};
  @override
  String? read(String path) => files[path];
  @override
  Future<void> write(String path, String json) async => files[path] = json;
}

void main() {
  late AppDatabase db;
  late OutboxRepository outbox;
  final requested = <String>[];

  CoreLoopRepository repo(Map<String, Object?> files, {CoreLoopCache? cache}) =>
      CoreLoopRepository(
        outbox: outbox,
        cache: cache,
        now: () =>
            DateTime.utc(2026, 12, 1, 23, 30), // = 2 Dec 00:30 in Algiers
        fetch: (url) async {
          requested.add(url.path);
          final f = files[url.path.substring(1)];
          if (f == null) throw Exception('404');
          return Uint8List.fromList(utf8.encode(jsonEncode(f)));
        },
      );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    outbox = OutboxRepository(db);
    requested.clear();
  });
  tearDown(() => db.close());

  test('first match: the starter file first', () async {
    final r = repo({
      'v1/starter/se.json': {
        'questions': [for (var i = 0; i < 5; i++) _q(i)],
      },
    });
    final qs = await r.loadFirstMatch('se', 'ar');
    expect(qs, hasLength(5));
    expect(qs!.first.question, 'سؤال 0');
    expect(requested, ['/v1/starter/se.json']);
  });

  test('first match: no starter -> today (Algiers) daily challenge', () async {
    final r = repo({
      'v1/daily5/se/2026-12-02.json': {
        'questions': [for (var i = 0; i < 5; i++) _q(i)],
      },
    });
    final qs = await r.loadFirstMatch('se', 'en');
    expect(qs, hasLength(5));
    expect(qs!.first.question, 'Question 0');
    expect(requested.last, '/v1/daily5/se/2026-12-02.json');
  });

  test(
    'first match: nothing reachable -> null (Home, never a dead end)',
    () async {
      expect(await repo({}).loadFirstMatch('m', 'ar'), isNull);
    },
  );

  test(
    'answers: one op per quiz question, choice mapped back to the source',
    () async {
      final r = repo({
        'v1/starter/se.json': {
          'questions': [
            _q(0, qid: 501, order: [2, 0, 1]),
            _q(1), // a card / set: no server question
            _q(2, qid: 503, order: [1, 2, 0]),
            _q(3, qid: 504, order: [0, 1, 2]),
          ],
        },
      });
      final qs = (await r.loadFirstMatch('se', 'ar'))!;
      await r.recordAnswers(qs, [1, 0, 2, -1]); // last one: time up
      final ops = await outbox.due();
      expect(ops.map((o) => o.kind), ['answer', 'answer']);
      final p = [for (final o in ops) jsonDecode(o.payloadJson) as Map];
      expect(p[0]['question_id'], 501);
      expect(p[0]['choice'], 0); // shown 1 -> source order[1] = 0
      expect(p[1]['question_id'], 503);
      expect(p[1]['choice'], 0); // shown 2 -> source order[2] = 0
    },
  );

  test('first match result: one op, values clamped', () async {
    await repo({})
        .recordFirstMatch(stream: 'se', score: 9, botScore: -1, seconds: 99999);
    final ops = await outbox.due();
    expect(ops.single.kind, 'first_match_done');
    final p = jsonDecode(ops.single.payloadJson) as Map;
    expect(p['stream'], 'se');
    expect(p['score'], 5);
    expect(p['bot_score'], 0);
    expect(p['seconds'], 3600);
    expect(p['at'], '2026-12-01T23:30:00.000Z');
  });

  test('offline: the copy kept by the prefetch is used', () async {
    final cache = _MapCache();
    await repo({
      'v1/starter/se.json': {
        'questions': [for (var i = 0; i < 5; i++) _q(i)],
      },
    }, cache: cache).prefetchFirstMatch(['se', 'm']);
    expect(cache.files.keys, [
      'v1/starter/se.json',
    ]); // m: not reachable, nothing kept
    final qs = await repo({}, cache: cache).loadFirstMatch('se', 'fr');
    expect(qs, hasLength(5));
  });

  test('a broken file is never kept', () async {
    final cache = _MapCache();
    await repo({
      'v1/starter/se.json': {'questions': []},
    }, cache: cache).prefetchFirstMatch(['se']);
    expect(cache.files, isEmpty);
  });
}
