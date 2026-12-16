import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/lessons/lesson_content.dart';
import 'package:kampuslink/data/lessons/lesson_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';

/// A V2 lesson as get_my_content_v2(module, chapter) sends it (SQL 141).
Map<String, dynamic> v2Lesson(
  int id, {
  int? v1,
  String chapter = 'chapter_01',
  int number = 1,
  int ep = 1,
  String title = 'V2 lesson',
}) => {
  'id': id,
  'ref': 'v2/$chapter/ep$ep',
  'v1_id': v1,
  'position': 1000000 + number * 100 + ep,
  'state': 'v2',
  'unit': {
    'ref': chapter,
    'number': number,
    'title': {'ar': 'الفصل $number', 'en': 'Chapter title $number'},
  },
  'estimated_minutes': 3,
  'i18n': {
    'en': {
      'title': '$title $id',
      'summary': 's',
      'blocks': [
        {'id': 'b1', 'type': 'paragraph', 'text': 'Text of $id'},
      ],
    },
  },
  'cards': [
    {
      'id': id * 10 + 1,
      'ref': 'c_001',
      'v1_id': null,
      'position': 0,
      'concept': 'kinetics',
      'i18n': {
        'en': {'front': 'Front $id', 'back': 'Back $id', 'explanation': null},
      },
    },
  ],
  'questions': [
    {
      'id': id * 10 + 2,
      'ref': 'q_001',
      'v1_id': null,
      'kind': 'mcq',
      'correct_index': 1,
      'position': 0,
      'i18n': {
        'en': {
          'prompt': 'Question $id?',
          'options': ['a', 'b', 'c'],
          'explanation': 'because',
        },
      },
    },
  ],
};

Map<String, dynamic> v2ModuleList(int module, int rev, List<(String, int)> chapters) => {
  'enabled': true,
  'tester': true,
  'modules': {
    '$module': {
      'rev': rev,
      'exams': false,
      'chapters': [
        for (final (ref, n) in chapters)
          {
            'ref': ref,
            'number': n,
            'title': {'en': 'Chapter title $n'},
            'lessons': 1,
          },
      ],
    },
  },
};

/// A fake get_my_content_v2: [chapters] = chapter ref -> lessons.
class FakeV2Server {
  FakeV2Server(this.module, this.chapters, {this.rev = 1});
  final int module;
  Map<String, List<Map<String, dynamic>>> chapters;
  int rev;
  bool down = false;
  bool enabled = true;
  final calls = <(int?, String?)>[];

  Future<Object?> call(int? m, String? ch) async {
    calls.add((m, ch));
    if (down) throw Exception('offline');
    if (!enabled) return {'enabled': false};
    if (m == null) {
      var n = 0;
      return v2ModuleList(module, rev, [for (final c in chapters.keys) (c, ++n)]);
    }
    if (m != module) return {'enabled': true, 'error': 'not_available'};
    return {
      'enabled': true,
      'module_id': m,
      'rev': rev,
      'chapter': ch,
      'lessons': chapters[ch] ?? const [],
      'items': const [],
      'skills': const [],
    };
  }
}

void main() {
  late AppDatabase db;
  late BundleImporter importer;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    importer = BundleImporter(db);
  });
  tearDown(() => db.close());

  group('V2 payload -> reader models (adapter)', () {
    test('usableLessons: only a real answer with lessons', () {
      expect(usableLessons(null), isNull);
      expect(usableLessons({'enabled': false}), isNull);
      expect(usableLessons({'enabled': true, 'error': 'not_available'}), isNull);
      expect(usableLessons({'enabled': true, 'lessons': []}), isNull);
      expect(
        usableLessons({
          'enabled': true,
          'lessons': [v2Lesson(5), {'ref': 'no id'}],
        })!.single['id'],
        5,
      );
    });

    test('v1LessonMap: V2 id -> V1 id when mapped', () {
      expect(
        v1LessonMap({
          'lessons': [v2Lesson(5, v1: 523), v2Lesson(6)],
        }),
        {5: 523},
      );
    });

    test('a stored V2 lesson reads in the normal reader models', () async {
      await importer.importLesson(v2LocalModuleId(3003), v2Lesson(900001, v1: 523));
      final row = await LessonRepository(db).lesson(900001);
      expect(row!.moduleId, -3003);
      expect(isV2LocalModule(row.moduleId), isTrue);
      final c = LessonContent.of(row, 'en');
      expect(c.title, 'V2 lesson 900001');
      expect(c.blocks.single['text'], 'Text of 900001');
      expect(c.unitNumber, 1);
      expect(c.unitKey, 'chapter_01');
      expect(c.unitTitle, 'Chapter title 1');
      final quiz = QuizRepository(
        db,
        OutboxRepository(db),
        ProgressRepository(db, OutboxRepository(db)),
      );
      final qs = await quiz.questions(900001, 'en');
      expect(qs.single.id, 9000012);
      expect(qs.single.options, ['a', 'b', 'c']);
      expect(qs.single.correctIndex, 1);
      final cards = await (db.select(db.cards)
            ..where((t) => t.lessonId.equals(900001)))
          .get();
      expect(cards.single.id, 9000011);
      expect(cards.single.moduleId, -3003);
    });
  });

  group('ContentV2Study (storage, offline, fallback)', () {
    test('prepare stores every chapter under -module; V1 queries see nothing', () async {
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1, v1: 523), v2Lesson(2, ep: 2)],
        'chapter_02': [v2Lesson(3, chapter: 'chapter_02', number: 2)],
      });
      final s = ContentV2Study(db, importer, server.call);
      final list = await s.refreshModules();
      final m = await s.prepare(list.single);
      expect(m, isNotNull);
      expect(m!.v1Lessons, {1: 523});
      final repo = LessonRepository(db);
      expect((await repo.watchLessons(-3003).first).map((i) => i.lesson.id), [1, 2, 3]);
      expect(await repo.watchLessons(3003).first, isEmpty);
      // the next lesson of a V2 lesson is V2
      expect((await repo.nextLesson((await repo.lesson(2))!))!.id, 3);

      // same rev again: no chapter call
      server.calls.clear();
      await s.prepare(list.single);
      expect(server.calls, isEmpty);
    });

    test('offline after one visit: cached list + stored rows', () async {
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1)],
      });
      final s = ContentV2Study(db, importer, server.call);
      await s.prepare((await s.refreshModules()).single);
      server.down = true;
      await expectLater(s.refreshModules(), throwsException);
      final cached = await s.cachedModules();
      expect(cached!.single.id, 3003);
      expect(cached.single.chapters.single.ref, 'chapter_01');
      expect(await s.prepare(cached.single), isNotNull);
    });

    test('never stored + no server = null (the page shows V1)', () async {
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1)],
      });
      final s = ContentV2Study(db, importer, server.call);
      final list = await s.refreshModules();
      server.down = true;
      expect(await s.prepare(list.single), isNull);
      // a chapter the server has no lessons for: null too
      server.down = false;
      server.chapters = {'chapter_01': []};
      expect(await s.prepare(list.single), isNull);
    });

    test('a new rev replaces the chapter; lessons that left are removed', () async {
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1), v2Lesson(2, ep: 2)],
      });
      final s = ContentV2Study(db, importer, server.call);
      await s.prepare((await s.refreshModules()).single);
      server
        ..rev = 2
        ..chapters = {
          'chapter_01': [v2Lesson(1, title: 'New'), v2Lesson(4, ep: 3)],
        };
      final m = await s.prepare((await s.refreshModules()).single);
      expect(m, isNotNull);
      final items = await LessonRepository(db).watchLessons(-3003).first;
      expect(items.map((i) => i.lesson.id), [1, 4]);
      expect(LessonContent.of(items.first.lesson, 'en').title, 'New 1');
      expect(await (db.select(db.cards)..where((t) => t.lessonId.equals(2))).get(), isEmpty);
    });

    test('no longer V2 for this account: the stored V2 rows go', () async {
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1)],
      });
      final s = ContentV2Study(db, importer, server.call);
      await s.prepare((await s.refreshModules()).single);
      server.enabled = false;
      expect(await s.refreshModules(), isEmpty);
      expect(await LessonRepository(db).watchLessons(-3003).first, isEmpty);
      expect(await s.cachedModules(), isEmpty);
    });

    test('the V1 lessons are never touched', () async {
      await importer.importLesson(3003, {
        ...v2Lesson(523),
        'unit': {'number': 1},
      });
      final server = FakeV2Server(3003, {
        'chapter_01': [v2Lesson(1, v1: 523)],
      });
      final s = ContentV2Study(db, importer, server.call);
      await s.prepare((await s.refreshModules()).single);
      server.enabled = false;
      await s.refreshModules();
      final v1 = await LessonRepository(db).watchLessons(3003).first;
      expect(v1.single.lesson.id, 523);
      expect(v1.single.lesson.moduleId, 3003);
    });
  });

  test('V2Chapter keeps the chapter title from the server', () {
    final m = parseV2Modules(v2ModuleList(3003, 1, [('chapter_01', 1)]));
    expect(m.single.chapters.single.title, {'en': 'Chapter title 1'});
  });
}
