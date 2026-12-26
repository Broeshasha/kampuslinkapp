// Founder, 26 Dec: Daily 5 is never empty, from day one, for every stream.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_phone.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/tech_option.dart' show techOptionCodes, techOptionModules;
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Outbox implements OutboxRepository {
  final ops = <(String, Map<String, Object?>)>[];
  @override
  Future<String> enqueue(String kind, Map<String, Object?> payload, {String? replaceKey}) async {
    ops.add((kind, payload));
    return 'op';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _MapCache implements CoreLoopCache {
  final files = <String, String>{};
  @override
  String? read(String path) => files[path];
  @override
  Future<void> write(String path, String json) async => files[path] = json;
}

/// A file of [n] questions; [name] is in every prompt.
String _file(String name, {int n = 5}) => jsonEncode({
  'questions': [
    for (var i = 0; i < n; i++)
      {
        'id': 'q:$i',
        'subject': 'svt',
        'correct': 0,
        'ar': {'prompt': '$name $i', 'options': ['أ', 'ب'], 'solution': 'ح'},
      },
  ],
});

void main() {
  late _MapCache cache;
  late Map<String, String> cdn;
  late List<String> asked;
  late bool online;
  late DateTime now;
  late _Outbox outbox;
  int? tech;
  Map<String, Object?>? phone;

  setUp(() {
    cache = _MapCache();
    cdn = {};
    asked = [];
    online = true;
    now = DateTime.utc(2026, 12, 26, 10);
    outbox = _Outbox();
    tech = null;
    phone = null;
  });

  // a new one each time = the app was closed and opened again
  CoreLoopRepository repo() => CoreLoopRepository(
    outbox: outbox,
    cache: cache,
    now: () => now,
    techModule: () => tech,
    phoneQuestions: (_) async => phone,
    fetch: (url) async {
      final path = url.path.substring(1);
      asked.add(path);
      if (!online) throw const SocketException('offline');
      final f = cdn[path];
      if (f == null) throw http.ClientException('404', url);
      return Uint8List.fromList(utf8.encode(f));
    },
  );

  Future<String?> first(String stream) async => (await repo().loadDaily5(stream, 'ar'))?.first.question;

  for (final stream in ['se', 'm', 'mtm', 'ge']) {
    group('new student, $stream', () {
      test("today's file, with no history at all", () async {
        cdn['v1/daily5/$stream/2026-12-26.json'] = _file('today');
        expect(await repo().loadDaily5(stream, 'ar'), hasLength(5));
        expect(asked, ['v1/daily5/$stream/2026-12-26.json']);
      });

      test('file missing, or fewer than 3 questions: the starter file', () async {
        cdn['v1/starter/$stream.json'] = _file('starter');
        expect(await first(stream), 'starter 0');
        cache.files.clear();
        cdn['v1/daily5/$stream/2026-12-26.json'] = _file('short', n: 2);
        expect(await first(stream), 'starter 0');
      });

      test('first use offline: the starter kept by the onboarding, else the lessons on the phone, else null', () async {
        online = false;
        expect(await first(stream), isNull);
        phone = jsonDecode(_file('phone')) as Map<String, Object?>;
        expect(await first(stream), 'phone 0');
        cache.files.clear();
        cache.files['v1/starter/$stream.json'] = _file('starter');
        expect(await first(stream), 'starter 0');
      });
    });
  }

  test('file missing: the newest older day on the phone comes before the starter', () async {
    cdn['v1/starter/se.json'] = _file('starter');
    cache.files['v1/daily5/se/2026-12-20.json'] = _file('old');
    cache.files['v1/daily5/se/2026-12-24.json'] = _file('newer');
    cache.files['v1/daily5/se/2026-12-27.json'] = _file('tomorrow');
    cache.files['v1/daily5/m/2026-12-25.json'] = _file('other stream');
    expect(await first('se'), 'newer 0');
  });

  test('never another stream', () async {
    for (final s in ['se', 'm']) {
      cdn['v1/starter/$s.json'] = _file(s);
      cdn['v1/daily5/$s/2026-12-26.json'] = _file(s);
    }
    expect(await first('ge'), isNull);
  });

  test('the set of the day stays the same all day, even when the real file arrives later', () async {
    online = false;
    cache.files['v1/daily5/se/2026-12-25.json'] = _file('yesterday');
    expect(await first('se'), 'yesterday 0');
    online = true;
    cdn['v1/daily5/se/2026-12-26.json'] = _file('today');
    await repo().prefetchDaily5Ahead('se');
    expect(await first('se'), 'yesterday 0');
    now = DateTime.utc(2026, 12, 26, 23, 30); // 27 Dec in Algiers
    cdn['v1/daily5/se/2026-12-27.json'] = _file('next day');
    expect(await first('se'), 'next day 0');
  });

  test("a file changed on the CDN during the day does not change today's 5", () async {
    cdn['v1/daily5/se/2026-12-26.json'] = _file('morning');
    expect(await first('se'), 'morning 0');
    cdn['v1/daily5/se/2026-12-26.json'] = _file('evening');
    now = now.add(const Duration(hours: 5));
    expect(await first('se'), 'morning 0');
  });

  group('TM', () {
    test('every option has its module', () {
      expect([for (final c in techOptionCodes) techOptionModules[c]], [3016, 3017, 3018, 3019]);
    });

    test('no option: the shared file only', () async {
      cdn['v1/daily5/mtm/2026-12-26.json'] = _file('shared');
      expect(await first('mtm'), 'shared 0');
      expect(asked, ['v1/daily5/mtm/2026-12-26.json']);
    });

    test('option chosen: its file first; missing = shared, and the miss is remembered for the day', () async {
      tech = 3017;
      cdn['v1/daily5/mtm/2026-12-26.json'] = _file('shared');
      expect(await first('mtm'), 'shared 0');
      expect(asked, ['v1/daily5/mtm-3017/2026-12-26.json', 'v1/daily5/mtm/2026-12-26.json']);
      cache.files.remove('daily5_set');
      asked.clear();
      expect(await first('mtm'), 'shared 0');
      expect(asked.where((p) => p.contains('mtm-3017')), isEmpty);
      // the next day it is asked again
      now = now.add(const Duration(days: 1));
      cdn['v1/daily5/mtm-3017/2026-12-27.json'] = _file('electrical');
      expect(await first('mtm'), 'electrical 0');
    });

    test('offline is not a miss: asked again when the internet is back', () async {
      tech = 3018;
      online = false;
      expect(await first('mtm'), isNull);
      online = true;
      cdn['v1/daily5/mtm-3018/2026-12-26.json'] = _file('mechanical');
      expect(await first('mtm'), 'mechanical 0');
    });

    test('the option chosen after the first answers: same 5 until tomorrow', () async {
      cdn['v1/daily5/mtm/2026-12-26.json'] = _file('shared');
      cdn['v1/daily5/mtm-3016/2026-12-26.json'] = _file('civil');
      expect(await first('mtm'), 'shared 0');
      tech = 3016;
      expect(await first('mtm'), 'shared 0');
    });

    test('week ahead: option files, shared where missing, no 404 twice a day', () async {
      tech = 3017;
      for (var d = 26; d <= 32; d++) {
        final day = d <= 31 ? '2026-12-$d' : '2027-01-01';
        cdn['v1/daily5/mtm/$day.json'] = _file('shared $day');
        if (d < 28) cdn['v1/daily5/mtm-3017/$day.json'] = _file('electrical $day');
      }
      await repo().prefetchDaily5Ahead('mtm');
      expect(asked.where((p) => p.contains('mtm-3017')), hasLength(3)); // 2 files + 1 miss, then no more
      expect(asked.where((p) => p.contains('/mtm/')), hasLength(5));
      asked.clear();
      await repo().prefetchDaily5Ahead('mtm');
      expect(asked, isEmpty);
    });

    test('week ahead: a day not published yet is asked once a day', () async {
      await repo().prefetchDaily5Ahead('ge');
      expect(asked, hasLength(7));
      asked.clear();
      await repo().prefetchDaily5Ahead('ge');
      expect(asked, isEmpty);
    });
  });

  test("prune keeps the newest old day of each folder and today's set; misses go", () async {
    const p = 'core_loop_cache:';
    SharedPreferences.setMockInitialValues({
      '${p}v1/daily5/se/2026-12-10.json': 'a',
      '${p}v1/daily5/se/2026-12-12.json': 'newest',
      '${p}v1/daily5/mtm-3017/2026-12-09.json': 'newest of its folder',
      '${p}v1/daily5/m/2026-12-01.json': 'played today',
      '${p}v1/daily5/m/2026-12-26.json': 'arrived later',
      '${p}v1/daily5/m/2026-12-02.json.miss': '2026-12-02',
      '${p}daily5_set': jsonEncode({'day': '2026-12-26', 'stream': 'm', 'path': 'v1/daily5/m/2026-12-01.json'}),
    });
    final prefs = await SharedPreferences.getInstance();
    expect(await PrefsCoreLoopCache.prune(prefs, DateTime(2026, 12, 26, 10)), 2);
    expect(prefs.getString('${p}v1/daily5/se/2026-12-10.json'), isNull);
    expect(prefs.getString('${p}v1/daily5/m/2026-12-02.json.miss'), isNull);
    expect(prefs.getString('${p}v1/daily5/m/2026-12-01.json'), isNotNull);
  });

  group('questions already on the phone', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> module(int id, {int? rows, bool figure = false}) async {
      await db.into(db.modules).insert(ModulesCompanion.insert(id: Value(id.abs()), name: 'm$id'));
      await db.into(db.lessons).insert(
        LessonsCompanion.insert(
          id: Value(id.abs() * 10),
          moduleId: id,
          i18nJson: jsonEncode({'ar': {'title': 'درس'}}),
        ),
      );
      for (var i = 0; i < (rows ?? 4); i++) {
        await db.into(db.questions).insert(
          QuestionsCompanion.insert(
            id: Value(id.abs() * 100 + i),
            lessonId: id.abs() * 10,
            moduleId: id,
            kind: 'mcq',
            correctIndex: 1,
            i18nJson: jsonEncode({
              'ar': {
                'prompt': 'سؤال $i',
                'options': ['خطأ', 'صحيح', 'لا'],
                'explanation': 'شرح',
                if (figure) 'figure': {'svg': '<svg/>'},
              },
            }),
          ),
        );
      }
    }

    test('5 clean questions, mixed subjects, answers go to the right question', () async {
      await module(3001);
      await module(-3002); // only Content V2 rows
      await module(3003, figure: true); // figures: never here
      phone = await daily5FromPhone(db, '2026-12-26');
      online = false;
      final r = repo();
      final qs = (await r.loadDaily5('se', 'ar'))!;
      expect(qs, hasLength(5));
      expect({for (final q in qs) q.subject}, hasLength(2));
      expect(qs.every((q) => q.options[q.correct] == 'صحيح' && q.lessonId != 30030), isTrue);
      await r.recordAnswers(qs, [2, 1, 1, 1, 1]);
      expect(outbox.ops, hasLength(5));
      expect(outbox.ops.first.$2['question_id'], qs.first.questionId);
      expect(outbox.ops.first.$2['choice'], 2);
      // kept for the day: a new lesson on the phone changes nothing
      phone = null;
      expect([for (final q in (await repo().loadDaily5('se', 'ar'))!) q.questionId], [for (final q in qs) q.questionId]);
    });

    test('nothing usable: null', () async {
      expect(await daily5FromPhone(db, '2026-12-26'), isNull);
      await module(3001, rows: 2);
      expect(await daily5FromPhone(db, '2026-12-26'), isNull);
    });
  });
}
