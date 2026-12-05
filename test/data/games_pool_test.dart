import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/games/play_question.dart';

const _manifest = 'v1/m/3001/9-0123456789abcdef/manifest.json';

/// A bac module on the phone: 2 lessons of chapter 2 (8 questions, 4 cards
/// each), one carousel set; one figure question (never played).
Map<String, dynamic> _bundle() => {
  'module': {'id': 3001, 'name': 'SVT'},
  'version': 9,
  'languages': ['ar', 'en'],
  'lessons': [
    for (final l in [1, 2])
      {
        'id': 400 + l,
        'position': l,
        'unit': {
          'number': 2,
          'ref': 'chapter_02',
          'title': {'ar': 'الإنزيمات', 'en': 'Enzymes'},
        },
        'i18n': {
          'ar': {'title': 'درس $l', 'blocks': <Object?>[]},
          'en': {'title': 'Lesson $l', 'blocks': <Object?>[]},
        },
        'cards': [
          for (var c = 0; c < 4; c++)
            {
              'id': 900 + l * 10 + c,
              'position': c,
              'i18n': {
                'ar': {'front': 'سؤال $l$c', 'back': 'جواب $l$c\nشرح'},
                'en': {'front': 'Card $l$c?', 'back': 'answer $l$c\nwhy'},
              },
            },
        ],
        'questions': [
          for (var q = 0; q < 8; q++)
            {
              'id': 5000 + l * 100 + q,
              'kind': 'mcq',
              'correct_index': 1,
              'position': q,
              if (l == 2 && q == 7) 'figure': {'svg': '<svg/>'},
              'i18n': {
                'en': {'prompt': 'Q $l.$q?', 'options': ['x$q', 'right$q', 'z$q'], 'explanation': 'because'},
                'ar': {'prompt': 'س $l.$q؟', 'options': ['أ$q', 'صحيح$q', 'ج$q'], 'explanation': 'لأن'},
              },
            },
        ],
      },
  ],
  'sets': [
    {
      'id': 77,
      'lesson_id': 401,
      'slides': [
        {
          'id': 's2',
          'prompt': {'ar': 'ما الذي يخرج؟', 'en': 'What leaves?'},
          'options': [
            {'ar': 'نسخة', 'en': 'a copy'},
            {'ar': 'الأصل', 'en': 'the original'},
          ],
          'correct_index': 0,
          'explanation': {'ar': 'شرح', 'en': 'why'},
        },
      ],
    },
  ],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

List<Map<String, Object?>> _entries() => [
  for (final l in [1, 2])
    for (var q = 0; q < 8; q++)
      {
        'id': 'q:${5000 + l * 100 + q}',
        'src': 'quiz',
        'kind': q == 0 ? 'boss' : 'recall',
        'level': q == 0 ? 3 : 1 + q % 2,
        'lesson_id': 400 + l,
        'question_id': 5000 + l * 100 + q,
        'chapter_ref': 'chapter_02',
        'bac': q == 0 ? 2019 : null,
        'duel_ok': true,
      },
  {
    'id': 'c:910',
    'src': 'card',
    'kind': 'recall',
    'level': 1,
    'card_id': 910,
    'option_cards': [910, 911, 912],
    'correct': 0,
    'chapter_ref': 'chapter_02',
    'duel_ok': true,
  },
  {
    'id': 's:77:s2',
    'src': 'set',
    'kind': 'concept',
    'level': 2,
    'set_id': 77,
    'slide_id': 's2',
    'chapter_ref': 'chapter_02',
    'duel_ok': true,
  },
  {'id': 'q:1', 'src': 'quiz', 'question_id': 1, 'duel_ok': false},
];

void main() {
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await BundleImporter(db).importBundle(_bundle());
  });
  tearDown(() => db.close());

  DuelPoolStore store({String? path = _manifest, List<String>? calls}) {
    final blob = utf8.encode(jsonEncode({'entries': _entries()}));
    final sha = sha256.convert(blob).toString();
    final manifest = utf8.encode(jsonEncode({
      'duels': [
        {'chapter_ref': 'chapter_02', 'path': 'v1/b/$sha.json', 'sha256': sha},
      ],
    }));
    return DuelPoolStore(
      db: db,
      manifestPath: (_) => path,
      get: (url) async {
        calls?.add(url.path);
        return Uint8List.fromList(url.path.endsWith('manifest.json') ? manifest : blob);
      },
    );
  }

  test('pools come from the CDN once, then from the phone (offline)', () async {
    final calls = <String>[];
    final s = store(calls: calls);
    expect(await s.refresh(3001), isTrue);
    expect(calls.length, 2);
    expect(await s.refresh(3001), isFalse); // same manifest: no download
    expect(calls.length, 2);
    final pools = await store(path: null).cached(3001);
    expect(pools.chapters['chapter_02']!.length, 18); // duel_ok false dropped
  });

  test('a wrong hash is refused (nothing stored)', () async {
    final bad = DuelPoolStore(
      db: db,
      manifestPath: (_) => _manifest,
      get: (url) async => Uint8List.fromList(utf8.encode(url.path.endsWith('manifest.json')
          ? jsonEncode({
              'duels': [
                {'chapter_ref': 'chapter_02', 'path': 'v1/b/${'0' * 64}.json', 'sha256': '0' * 64},
              ],
            })
          : jsonEncode({'entries': _entries()}))),
    );
    expect(await bad.refresh(3001), isFalse);
    expect((await bad.cached(3001)).isEmpty, isTrue);
  });

  test('entries become real questions from the stored lessons, cards and sets', () async {
    await store().refresh(3001);
    final pools = await store().cached(3001);
    final r = await PoolResolver.load(db, 3001);
    final qs = [for (final e in pools.chapters['chapter_02']!) ?r.resolve(e, 'en')];
    expect(qs.length, 17); // 16 quiz - 1 figure + 1 card + 1 set
    final quiz = qs.firstWhere((q) => q.id == 'q:5100');
    expect((quiz.prompt, quiz.options[quiz.correct], quiz.bacYear, quiz.kind), ('Q 1.0?', 'right0', 2019, 'boss'));
    final card = qs.firstWhere((q) => q.id == 'c:910');
    expect(card.options, ['answer 10', 'answer 11', 'answer 12']);
    final set = qs.firstWhere((q) => q.id == 's:77:s2');
    expect((set.prompt, set.lessonId), ('What leaves?', 401));
    expect(r.resolve(pools.chapters['chapter_02']!.first, 'ar')!.prompt, 'س 1.0؟');
    expect(r.lessonCards(401, 'en').length, 4);
    expect(r.lessonQuestions(402, 'en').length, 7);
  });

  test('the module map: one world per chapter with a pool', () async {
    await store().refresh(3001);
    final m = await buildGameModule(
      moduleId: 3001,
      lang: 'en',
      pools: await store().cached(3001),
      resolver: await PoolResolver.load(db, 3001),
      lessonsDone: const {},
      seed: 1,
    );
    expect(m.worlds.single.title, 'Enzymes');
    expect(m.worlds.single.number, 2);
    expect(m.worlds.single.levels.length, 10);
    expect(m.levelOfLesson(401)?.level, 1);
    expect(m.levelOfLesson(402)?.level, 5);
  });
}
