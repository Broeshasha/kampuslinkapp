import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/assess/v2_assess.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/local_data.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/assess/assess_entries.dart';
import 'package:kampuslink/features/assess/practice_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_v2_study_test.dart' show v2Lesson, v2ModuleList;
import 'v2_assess_data.dart';

/// get_my_content_v2 with items; chapters: ref -> items.
class V2Server {
  V2Server(this.module, this.items);
  final int module;
  Map<String, List<Map<String, dynamic>>> items;
  int rev = 1;
  bool down = false;
  bool enabled = true;
  final calls = <String?>[];

  Future<Object?> call(int? m, String? ch) async {
    calls.add(ch);
    if (down) throw Exception('offline');
    if (!enabled) return {'enabled': false};
    if (m == null) {
      var n = 0;
      return v2ModuleList(module, rev, [for (final c in items.keys) (c, ++n)]);
    }
    final n = items.keys.toList().indexOf(ch!) + 1;
    return {
      'enabled': true,
      'module_id': m,
      'rev': rev,
      'chapter': ch,
      'lessons': [v2Lesson(900 + n, chapter: ch, number: n)],
      'items': items[ch],
      'skills': const [],
    };
  }
}

void main() {
  late AppDatabase db;
  setUp(
    () => db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true)),
  );
  tearDown(() => db.close());

  AssessStore store() => AssessStore(db, OutboxRepository(db));
  ContentV2Study study(V2Server s) => ContentV2Study(db, BundleImporter(db), s.call);
  Map<String, dynamic> payload(List<Map<String, dynamic>> items, [String ch = 'chapter_01']) => {
    'chapter': ch,
    'items': items,
  };

  test('local ids: negative, stable, different per module, chapter, kind and ref', () {
    final ids = {
      for (final m in v2AssessModules)
        for (final c in ['chapter_01', 'chapter_02'])
          for (final k in ['practice', 'exam'])
            for (var i = 0; i < 100; i++) v2AssessId(m, c, k, '$c/p_$i'),
    };
    expect(ids.length, v2AssessModules.length * 400);
    expect(ids.every(isLocalAssessId), isTrue);
    // pinned: a change here would lose what students already did
    expect(v2AssessId(3016, 'chapter_01', 'practice', 'chapter_01/p_01'), -100805576706938);
    // the position does not matter
    final a = v2PracticeItems(3016, payload([v2Practice('p_01', position: 1)])).single['id'];
    final b = v2PracticeItems(3016, payload([v2Practice('p_00', position: 1), v2Practice('p_01', position: 9)])).last['id'];
    expect(a, b);
  });

  test('an incomplete item is left out, never shown half', () {
    Map<String, dynamic> with_(String ref, Map<String, dynamic> body) => v2Practice(ref, body: body);
    final noPrompt = v2Part('q1')..remove('prompt');
    final noSolution = v2Part('q1')
      ..remove('solution_steps')
      ..remove('final_answer');
    final out = v2PracticeItems(
      3016,
      payload([
        v2Practice('ok'),
        with_('no_title', {'title': null}),
        with_('no_statement', {
          'statement': {'ar': ' '},
        }),
        with_('no_parts', {'parts': const []}),
        with_('no_prompt', {
          'parts': [v2Part('q0'), noPrompt],
        }),
        with_('no_solution', {
          'parts': [noSolution],
        }),
        with_('same_part_twice', {
          'parts': [v2Part('q1'), v2Part('q1')],
        }),
        with_('no_drawing', {
          'figure': {
            'caption': {'ar': 'x'},
          },
        }),
        with_('bad_drawing', {'figure': v2Figure('x', 'x', drawing: '<svg viewBox="0 0 1 1"><script/></svg>')}),
        with_('half_translated', {
          'title': {'ar': 'عنوان'},
          'statement': {'en': 'English only'},
        }),
        {'kind': 'exam', 'ref': 'bac_2018_s1', 'body': const {}},
      ]),
    );
    expect([for (final x in out) x['ref']], ['ok']);
  });

  test('a drawing that is not the answer key goes with the question', () {
    final p = PracticeItem.fromMap(
      v2PracticeItems(
        3017,
        payload([
          v2Practice('p', body: {
            'parts': [
              v2Part('q1', figure: v2Figure('وثيقة الإجابة 2', 'Answer document 2')),
              v2Part('q2', figure: v2Figure('✅ الإجابة النموذجية', '✅ Model answer')),
            ],
          }),
        ]),
      ).single,
      'ar',
    );
    expect(p.parts[0].promptFigure, isNotNull);
    expect(p.parts[0].figure, isNull);
    expect(p.parts[1].promptFigure, isNull);
    expect(p.parts[1].figure, isNotNull);
  });

  test('practice is kept with the chapters: nothing more is downloaded', () async {
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
      'chapter_02': const [],
    });
    final s = study(server);
    final m = (await s.refreshModules()).single;
    await s.prepare(m);
    expect(await s.assess.practiceCount(3016, 'chapter_01'), 1);
    expect(await s.assess.practiceCount(3016, 'chapter_02'), 0);
    final calls = server.calls.length;
    server.down = true;
    expect(await s.practiceChapter(m, 'chapter_01'), hasLength(1));
    expect(server.calls.length, calls);
  });

  test('a chapter stored by build 22: one file, once, when it is opened', () async {
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
      'chapter_02': [v2Practice('chapter_02/p_01')],
    });
    final s = study(server);
    final m = (await s.refreshModules()).single;
    await s.prepare(m);
    await s.assess.forget(3016); // what build 22 left on the phone
    server.calls.clear();
    await s.prepare(m);
    expect(server.calls, isEmpty, reason: 'the subject is not downloaded again');
    expect(await s.assess.practiceCount(3016, 'chapter_02'), isNull);
    server.down = true;
    await expectLater(s.practiceChapter(m, 'chapter_02'), throwsException);
    server.down = false;
    server.calls.clear();
    expect(await s.practiceChapter(m, 'chapter_02'), hasLength(1));
    expect(await s.practiceChapter(m, 'chapter_02'), hasLength(1));
    expect(server.calls, ['chapter_02']);
  });

  test('progress: kept over a restart and a content update, wiped at sign-out, never queued', () async {
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01'), v2Practice('chapter_01/p_02', position: 2)],
    });
    final s = study(server);
    await s.prepare((await s.refreshModules()).single);
    final m = (await s.cachedModules())!.single;
    final id = (await s.practiceChapter(m, 'chapter_01')).last['id'] as int;
    await store().savePracticeProgress(id, hintsSeen: 1);
    await store().savePracticeProgress(id, solutionSeen: true);
    await store().savePracticeProgress(id, rating: 'got_it');
    expect(await db.select(db.outbox).get(), isEmpty);
    // a new revision: other order, one item less
    server
      ..rev = 2
      ..items = {
        'chapter_01': [v2Practice('chapter_01/p_02', position: 1)],
      };
    await s.prepare((await s.refreshModules()).single);
    final again = await s.practiceChapter(m, 'chapter_01');
    expect(again.single['id'], id);
    // a new store object = after a restart
    expect((await store().practiceProgress(id))['self_rating'], 'got_it');
    // V2 closed for the module: the texts go, the student's work stays
    server.enabled = false;
    await s.refreshModules();
    expect(await s.assess.practice(3016, 'chapter_01'), isNull);
    expect((await store().practiceProgress(id))['self_rating'], 'got_it');
    SharedPreferences.setMockInitialValues({});
    await wipeLocalData(db, await SharedPreferences.getInstance());
    expect((await store().practiceProgress(id))['self_rating'], isNull);
  });

  Future<void> pump(WidgetTester t, V2Server server, Widget child, {Locale locale = const Locale('en')}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          contentV2StudyProvider.overrideWithValue(study(server)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: child,
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('entries: practice only, and nothing for a subject without items', (t) async {
    await pump(
      t,
      V2Server(3009, {
        'chapter_01': [frenchPractice('chapter_01/fr01_p01')],
      }),
      const Scaffold(body: AssessEntries(moduleId: 3009)),
    );
    expect(find.byKey(const ValueKey('entry-practice')), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-exams')), findsNothing);
  });

  testWidgets('entries: no practice at all, no entry', (t) async {
    await pump(t, V2Server(3016, {'chapter_01': const []}), const Scaffold(body: AssessEntries(moduleId: 3016)));
    expect(find.byKey(const ValueKey('entry-practice')), findsNothing);
  });

  testWidgets('a V1 subject is not asked to V2', (t) async {
    final server = V2Server(3003, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
    });
    await pump(t, server, const Scaffold(body: AssessEntries(moduleId: 3003)));
    expect(find.byKey(const ValueKey('entry-practice')), findsNothing);
    expect(server.calls, isEmpty);
  });

  testWidgets('practice item: solve, solution, rating with "this phone only", nothing queued', (t) async {
    t.view.physicalSize = const Size(720, 9000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
    });
    final id = v2AssessId(3016, 'chapter_01', 'practice', 'chapter_01/p_01');
    await pump(
      t,
      server,
      PracticeItemPage(moduleId: 3016, chapterRef: 'chapter_01', practiceId: id, number: 1),
      locale: const Locale('ar'),
    );
    expect(t.takeException(), isNull);
    expect(find.byIcon(Icons.flag_outlined), findsNothing);
    expect(find.byKey(const ValueKey('phone-only')), findsNothing);
    final l10n = AppLocalizations.of(t.element(find.byType(PracticeItemPage)));
    await t.tap(find.text(l10n.practiceShowSolution));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const ValueKey('phone-only')), findsOneWidget);
    await t.tap(find.byType(ChoiceChip).first);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect((await store().practiceProgress(id))['self_rating'], isNotNull);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('the French subject stays French, left to right, in an Arabic app', (t) async {
    await pump(
      t,
      V2Server(3009, {
        'chapter_01': [frenchPractice('chapter_01/fr01_p01')],
      }),
      PracticeItemPage(
        moduleId: 3009,
        chapterRef: 'chapter_01',
        practiceId: v2AssessId(3009, 'chapter_01', 'practice', 'chapter_01/fr01_p01'),
        number: 1,
      ),
      locale: const Locale('ar'),
    );
    final text = find.textContaining('quinzaine de lignes', findRichText: true);
    expect(text, findsWidgets);
    expect(Directionality.of(t.element(text.first)), TextDirection.ltr);
    expect(find.text('على نمط البكالوريا (فهمت)'), findsOneWidget);
  });

  testWidgets('a chapter that cannot be reached says so and can be tried again', (t) async {
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
    });
    final s = study(server);
    await s.prepare((await s.refreshModules()).single);
    await s.assess.forget(3016);
    server.down = true;
    await pump(t, server, const PracticeChapterPage(moduleId: 3016, chapterRef: 'chapter_01', unitNumber: 1));
    expect(find.text('Could not download this. Check your connection.'), findsOneWidget);
    server.down = false;
    await t.tap(find.text('Try again'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('The bar exercise', findRichText: true), findsWidgets);
  });
}
