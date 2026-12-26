import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/assess/v2_assess.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/content/content_v2_cdn.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/local_data.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/assess/assess_entries.dart';
import 'package:kampuslink/features/assess/exam_pages.dart';
import 'package:kampuslink/features/assess/exam_step_page.dart';
import 'package:kampuslink/features/assess/practice_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'v2_assess_data.dart';

List<Map<String, dynamic>> asMapList(Object? v) => [
  for (final e in v! as List) (e as Map).cast<String, dynamic>(),
];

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
              v2Part('q3', figure: v2Figure('المخططان (الحل)', 'T(x) and Mf(x) diagrams (solution)')),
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
    expect(p.parts[2].promptFigure, isNull);
    expect(p.parts[2].figure, isNotNull);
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

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  test('a paper is shown whole or not at all', () {
    Map<String, dynamic> with_(String ref, Map<String, dynamic> body) => v2Exam(ref, body: body);
    final whole = asMapList((v2Exam('x')['body'] as Map)['exercises']);
    final noAnswer = v2Part('q9', points: 8)
      ..remove('solution_steps')
      ..remove('final_answer');
    final out = v2ExamPapers(
      3016,
      payload([
        v2Exam('bac_2018_s1'),
        with_('empty', {'exercises': const []}),
        with_('one_exercise', {'total_points': 12, 'exercises': [whole.first]}),
        with_('points_missing', {'exercises': [whole.first]}),
        with_('part_without_answer', {
          'exercises': [
            whole.first,
            {...whole.last, 'parts': [noAnswer]},
          ],
        }),
        with_('no_duration', {'duration_min': null}),
        with_('bad_extra', {
          'exercises': [
            {...whole.first, 'figures_extra': [v2Figure('x', 'x', drawing: '<svg/>')]},
            whole.last,
          ],
        }),
      ], 'exams'),
    );
    expect([for (final p in out) p['ref']], ['bac_2018_s1']);
    final paper = ExamPaper.fromMap(out.single, 'ar');
    expect(paper.maxByKey, {'ex1/q1': 6, 'ex1/q2': 6, 'ex2/q1': 8});
    expect(ExamPaper.fromMap(examRow(out.single), 'ar').maxByKey, paper.maxByKey);
    final ex = paper.exercises.first;
    expect(ex.moreFigures, hasLength(1));
    expect(ex.parts[0].promptFigure, isNotNull);
    expect(ex.parts[0].figure, isNull, reason: 'a question document, not the answer');
    expect(ex.parts[1].figure, isNotNull);
    expect(ex.parts[1].promptFigure, isNull, reason: 'the answer key is never shown during the exam');
    expect(ex.parts[0].tag, '1أ)');
    expect(ex.parts[1].tag, '', reason: 'the text already starts with its number');
    expect(ExamPaper.fromMap(out.single, 'en').exercises.first.parts[0].tag, '1a)');
  });

  test('exams file: only when opened, kept offline, not asked again when it did not change', () async {
    final server = V2Server(3016, {
      'chapter_01': [v2Practice('chapter_01/p_01')],
    })..exams = [v2Exam('bac_2018_s1'), v2Exam('bac_2018_s2', position: 2)];
    final urls = <String>[];
    final files = <String, List<int>>{};
    var down = false;
    Future<V2Module> publish() async {
      final chapters = <String, Object>{};
      for (final c in ['chapter_01', 'exams']) {
        final body = {...(await server.call(3016, c))! as Map}..remove('rev');
        final bytes = utf8.encode(jsonEncode(body));
        final path = 'v2/b/${sha256.convert(bytes)}.json';
        files[path] = bytes;
        chapters[c] = {'path': path};
      }
      final path = 'v2/m/3016/${server.rev}-0123456789abcdef/manifest.json';
      files[path] = utf8.encode(
        jsonEncode({'schema': 1, 'module_id': 3016, 'rev': server.rev, 'chapters': chapters}),
      );
      return V2Module(3016, const [V2Chapter('chapter_01', 1, 1)], true, server.rev, cdnPath: path);
    }

    Future<Uint8List> get(Uri url) async {
      final path = url.path.substring(1);
      urls.add(path);
      if (down) throw Exception('offline');
      return Uint8List.fromList(files[path]!);
    }

    ContentV2Study fresh() => ContentV2Study(
      db,
      BundleImporter(db),
      (m, c) async => throw StateError('the database is not asked'),
      cdn: ContentV2Cdn(get),
    );
    var m = await publish();
    await fresh().prepare(m);
    expect(urls, hasLength(2), reason: 'manifest + chapter, not the exams');
    expect(await fresh().assess.exams(3016), isNull);
    down = true;
    await expectLater(fresh().examPapers(m), throwsException);
    down = false;
    urls.clear();
    final papers = await fresh().examPapers(m);
    expect(papers, hasLength(2));
    expect(urls, hasLength(2));
    // offline, after a restart
    down = true;
    urls.clear();
    expect(await fresh().examPapers(m), hasLength(2));
    expect(urls, isEmpty);
    final id = papers.first['id'] as int;
    expect(id, v2AssessId(3016, 'exams', 'exam', 'bac_2018_s1'));
    expect((await fresh().assess.paper(id))!['exercises'], hasLength(2));
    // a new revision with the same papers: the small manifest only
    down = false;
    server.rev = 2;
    m = await publish();
    expect(await fresh().examPapers(m), hasLength(2));
    expect(urls, hasLength(1));
    // a new revision with other papers, first without network
    server
      ..rev = 3
      ..exams = [v2Exam('bac_2018_s1', position: 5)];
    m = await publish();
    down = true;
    expect(await fresh().examPapers(m), hasLength(2), reason: 'the copy on the phone');
    down = false;
    expect((await fresh().examPapers(m)).single['id'], id);
    expect(await fresh().assess.paper(papers.last['id'] as int), isNull);
    await fresh().forget(3016);
    expect(await fresh().assess.paper(id), isNull);
    expect(await fresh().assess.exams(3016), isNull);
  });

  test('exam attempts of these papers stay on the phone', () async {
    final id = v2AssessId(3016, 'exams', 'exam', 'bac_2018_s1');
    final now = DateTime(2026, 12, 26, 10);
    final a = ExamAttempt(attemptId: 'a', paperId: id, status: AttemptStatus.inProgress, startedAt: now, at: now);
    await store().saveAttempt(a);
    await store().saveAttempt(a.copyWith(status: AttemptStatus.finished, finishedAt: now, at: now));
    await store().saveAttempt(a.copyWith(status: AttemptStatus.finished, at: now, scores: {'ex1/q1': 4}));
    expect(await db.select(db.outbox).get(), isEmpty);
    await ContentV2Study(db, BundleImporter(db), (m, c) async => null).forget(3016);
    expect((await store().attempts(id)).single.scores, {'ex1/q1': 4.0});
    SharedPreferences.setMockInitialValues({});
    await wipeLocalData(db, await SharedPreferences.getInstance());
    expect(await store().attempts(id), isEmpty);
    // a server paper is still sent
    await store().saveAttempt(ExamAttempt(attemptId: 'b', paperId: 17, status: AttemptStatus.inProgress, startedAt: now, at: now));
    expect(await db.select(db.outbox).get(), hasLength(1));
  });

  Future<void> pump(WidgetTester t, V2Server server, Widget child, {Locale locale = const Locale('en'), bool on = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          contentV2StudyProvider.overrideWithValue(study(server)),
          phase2FlagsProvider.overrideWithValue(Phase2Flags(v2Practice: on)),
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

  for (final (on, module) in [(true, 3025), (true, 3031), (true, 3040), (false, 3016), (false, 3025)]) {
    testWidgets('module $module, switch v2_practice_exams ${on ? 'as it is' : 'off'}', (t) async {
      final server = V2Server(module, {
        'chapter_01': [module == 3031 ? frenchPractice('chapter_01/p_01') : v2Practice('chapter_01/p_01')],
      })..exams = [v2Practice('unused')];
      await pump(t, server, Scaffold(body: AssessEntries(moduleId: module)), on: on);
      final found = on ? findsOneWidget : findsNothing;
      expect(find.byKey(const ValueKey('entry-practice')), found);
      expect(find.byKey(const ValueKey('entry-exams')), found);
      if (!on) expect(server.calls, isEmpty);
    });
  }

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

  testWidgets('papers: nothing downloaded before the list is opened; then the count', (t) async {
    final server = V2Server(3016, {'chapter_01': const []})..exams = [v2Exam('bac_2018_s1')];
    await pump(t, server, const Scaffold(body: AssessEntries(moduleId: 3016)));
    expect(find.byKey(const ValueKey('entry-exams')), findsOneWidget);
    expect(find.text('Tap to download'), findsOneWidget);
    expect(server.calls, isNot(contains('exams')));
    await pump(t, server, const ExamListPage(moduleId: 3016));
    await settle(t);
    expect(server.calls.where((c) => c == 'exams'), hasLength(1));
    expect(find.text('Bac 2018 - technical maths (civil engineering) - subject 1'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  });

  testWidgets('papers without network: says so, try again works', (t) async {
    final server = V2Server(3016, {'chapter_01': const []})..exams = [v2Exam('bac_2018_s1')];
    final s = study(server);
    await s.prepare((await s.refreshModules()).single);
    server.down = true;
    await pump(t, server, const ExamListPage(moduleId: 3016));
    expect(find.text('Could not download this. Check your connection.'), findsOneWidget);
    server.down = false;
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(find.textContaining('Bac 2018'), findsOneWidget);
  });

  testWidgets('exam: documents of the question during it, the key after it, result on this phone only', (t) async {
    t.view.physicalSize = const Size(720, 12000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = V2Server(3016, {'chapter_01': const []})..exams = [v2Exam('bac_2018_s1')];
    final s = study(server);
    final id = (await s.examPapers((await s.refreshModules()).single)).single['id'] as int;
    final now = DateTime.now();
    await store().saveAttempt(
      ExamAttempt(attemptId: 'a', paperId: id, status: AttemptStatus.inProgress, startedAt: now, at: now),
    );
    await pump(t, server, ExamPage(paperId: id, attemptId: 'a'), locale: const Locale('ar'));
    expect(t.takeException(), isNull);
    expect(find.textContaining('وثيقة الإجابة 1', findRichText: true), findsWidgets);
    expect(find.textContaining('المقطع العرضي', findRichText: true), findsWidgets);
    expect(find.textContaining('الإجابة النموذجية', findRichText: true), findsNothing);
    expect(find.byKey(const ValueKey('phone-only')), findsNothing);
    final l10n = AppLocalizations.of(t.element(find.byType(ExamPage)));
    await t.tap(find.text(l10n.examFinish));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, l10n.examFinish));
    await settle(t);
    expect(find.textContaining('الإجابة النموذجية', findRichText: true), findsWidgets);
    expect(find.byKey(const ValueKey('phone-only')), findsOneWidget);
    expect(find.byIcon(Icons.flag_outlined), findsNothing);
    await t.tap(find.byKey(const ValueKey('plus-ex1/q1')));
    await settle(t);
    expect((await store().attempts(id)).single.scores, {'ex1/q1': 0.25});
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('question by question: the question document is there, the key is not', (t) async {
    t.view.physicalSize = const Size(720, 6000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = V2Server(3016, {'chapter_01': const []})..exams = [v2Exam('bac_2018_s1')];
    final s = study(server);
    final id = (await s.examPapers((await s.refreshModules()).single)).single['id'] as int;
    final now = DateTime.now();
    await store().saveAttempt(
      ExamAttempt(attemptId: 'a', paperId: id, status: AttemptStatus.inProgress, startedAt: now, at: now),
    );
    await pump(t, server, ExamStepPage(paperId: id, attemptId: 'a'));
    expect(find.textContaining('Answer document 1', findRichText: true), findsWidgets);
    expect(find.text('1a)'), findsOneWidget);
    final l10n = AppLocalizations.of(t.element(find.byType(ExamStepPage)));
    await t.tap(find.text(l10n.examNext));
    await settle(t);
    expect(find.textContaining('Draw the moment diagram', findRichText: true), findsWidgets);
    expect(find.textContaining('Model answer', findRichText: true), findsNothing);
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
