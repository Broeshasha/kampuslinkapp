// Founder, 26 Dec: a subject not studied yet showed only a sentence.
// 1) where the empty state really comes from, 2) it always gives things to do.
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/brain/skill_levels.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/brain/brain_config.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/brain/brain_plan_service.dart';
import 'package:kampuslink/data/catalog/catalog.dart' show catalogValueProvider;
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/brain/brain_session_page.dart';
import 'package:kampuslink/features/brain/placement_page.dart';
import 'package:kampuslink/features/brain/skill_map_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_v2_study_test.dart' show FakeV2Server, v2Lesson;

const _module = 3002;

/// A V2 lesson whose question and card carry a skill, like the real content.
Map<String, dynamic> _lesson(int id, String skill, {String chapter = 'chapter_01', int number = 1}) {
  final l = v2Lesson(id, chapter: chapter, number: number);
  return {
    ...l,
    'questions': [
      for (final q in l['questions'] as List) {...q as Map<String, dynamic>, 'skill_id': skill, 'difficulty': 1},
    ],
  };
}

class _Progress extends Daily5ProgressController {
  _Progress(this.done);
  final bool done;
  @override
  Daily5Progress build() => Daily5Progress(day: '2026-12-26', done: done);
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeV2Server server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    server = FakeV2Server(_module, {
      'chapter_01': [_lesson(900001, 'P-ONE')],
      'chapter_02': [_lesson(900002, 'P-TWO', chapter: 'chapter_02', number: 2)],
    });
  });

  /// The list of subjects always answers; the chapters only when [chapters].
  List<Override> overrides({bool chapters = true, String? stream = 'se', bool done = false}) => [
    sharedPrefsProvider.overrideWithValue(prefs),
    appDatabaseProvider.overrideWithValue(db),
    connectivityProvider.overrideWith((ref) => Stream.value(true)),
    catalogValueProvider.overrideWithValue(null),
    brainEnabledProvider.overrideWithValue(true),
    brainCdnProvider.overrideWithValue(
      BrainCdn(db, today: () => 1, fetch: (_) async => throw Exception('no brain files here')),
    ),
    contentV2EnabledProvider.overrideWithValue(true),
    contentV2CallProvider.overrideWithValue((m, ch) {
      if (m != null && !chapters) throw Exception('chapter not reachable');
      return server.call(m, ch);
    }),
    bacStreamProvider.overrideWithValue(stream),
    daily5ProgressProvider.overrideWith(() => _Progress(done)),
  ];

  Future<void> wait(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester t,
    Widget page, {
    bool chapters = true,
    String? stream = 'se',
    bool done = false,
    String lang = 'en',
    double scale = 1,
    Size size = const Size(360, 640),
    bool dark = true,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    Widget stub(String text) => Scaffold(body: Text(text));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          // opened like in the app: pushed above the tabs
          builder: (c, _) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push<void>(MaterialPageRoute(builder: (_) => page)),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(path: '/daily5', builder: (_, _) => stub('DAILY 5')),
        GoRoute(path: '/modules', builder: (_, _) => stub('STUDY')),
        GoRoute(path: '/modules/:m', builder: (_, s) => stub('SUBJECT ${s.pathParameters['m']}')),
        GoRoute(
          path: '/modules/:m/lesson/:l',
          builder: (_, s) => stub('LESSON ${s.pathParameters['m']}/${s.pathParameters['l']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: overrides(chapters: chapters, stream: stream, done: done),
        child: MaterialApp.router(
          theme: dark ? AppTheme.dark : AppTheme.light,
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await t.tap(find.text('open'));
    await wait(t);
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  }

  final daily5 = find.byKey(const ValueKey('start-here-daily5'));
  final lesson = find.byKey(const ValueKey('start-here-lesson'));

  group('the cause', () {
    ProviderContainer container({required bool chapters}) {
      final c = ProviderContainer(overrides: overrides(chapters: chapters));
      addTearDown(c.dispose);
      addTearDown(db.close);
      return c;
    }

    test('list of subjects known, chapters not on the phone: no brain context at all', () async {
      final c = container(chapters: false);
      await c.read(contentV2StudyProvider)!.refreshModules();
      expect(await c.read(brainPlanServiceProvider).storedModules(), [_module]);
      expect((await loadBrainModule(db, _module)).usable, isFalse);
      expect(await c.read(brainPlanServiceProvider).run(_module), isNull);
    });

    test('chapters on the phone, nothing studied: every skill is there, all "New"', () async {
      final c = container(chapters: true);
      expect(await c.read(contentV2StudyModuleProvider(_module).future), isNotNull);
      final run = (await c.read(brainPlanServiceProvider).run(_module))!;
      final dots = [for (final g in skillGroupsOf(run, 'en')) ...g.skills];
      expect(dots, hasLength(2));
      expect(dots.every((d) => d.level == SkillLevel.newSkill), isTrue);
    });
  });

  testWidgets('the map icon only shows once the chapters are on the phone', (t) async {
    await pump(t, const Scaffold(body: SkillMapButton(moduleId: _module)), chapters: false);
    expect(find.byKey(const ValueKey('skill-map-button')), findsNothing);
    await pump(t, const Scaffold(body: SkillMapButton(moduleId: _module)));
    expect(find.byKey(const ValueKey('skill-map-button')), findsOneWidget);
    await finish(t);
  });

  testWidgets('map of a subject never studied: its skills, no empty state', (t) async {
    await pump(t, const SkillMapPage(moduleId: _module));
    expect(find.byKey(const ValueKey('skill-map')), findsOneWidget);
    expect(find.text('P-ONE'), findsOneWidget);
    expect(find.text('P-TWO'), findsOneWidget);
    expect(daily5, findsNothing);
    await finish(t);
  });

  // the only way to reach an empty map from its icon: chapters stored without
  // their skills (an older copy whose new download failed)
  testWidgets('chapters stored without skills: icon there, map empty, with things to do', (t) async {
    server.chapters = {
      'chapter_01': [v2Lesson(900001)],
    };
    await pump(t, const Scaffold(body: SkillMapButton(moduleId: _module)));
    await t.tap(find.byKey(const ValueKey('skill-map-button')));
    await wait(t);
    expect(find.byKey(const ValueKey('skill-map')), findsNothing);
    expect(daily5, findsOneWidget);
    await t.tap(lesson);
    await wait(t);
    expect(find.text('LESSON $_module/900001'), findsOneWidget);
    await finish(t);
  });

  final pages = <String, Widget Function()>{
    'map': () => const SkillMapPage(moduleId: _module),
    'session': () => BrainSessionPage(moduleId: _module, runOverride: () async => null),
    'level check': () => const PlacementPage(subjectsOverride: []),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('empty $name: Daily 5 first, then a lesson', (t) async {
      for (final stream in ['se', 'm', 'mtm', 'ge']) {
        await pump(t, page(), chapters: false, stream: stream);
        expect(daily5, findsOneWidget, reason: stream);
        expect(lesson, findsOneWidget, reason: stream);
        expect(find.textContaining('fills in'), findsNothing);
      }
      await t.tap(daily5);
      await wait(t);
      expect(find.text('DAILY 5'), findsOneWidget);
      await finish(t);
    });

    testWidgets('empty $name: Daily 5 done, or stream not known: the lesson is the main button', (t) async {
      for (final (done, stream) in [(true, 'se'), (false, null)]) {
        await pump(t, page(), chapters: false, done: done, stream: stream);
        expect(daily5, findsNothing);
        expect(t.widget(lesson), isA<FilledButton>());
      }
      await finish(t);
    });

    testWidgets('empty $name: small phone, big text, ar / fr, light and dark', (t) async {
      for (final (lang, dark, size) in [
        ('ar', true, const Size(320, 568)),
        ('fr', false, const Size(320, 568)),
        ('ar', false, const Size(640, 320)),
      ]) {
        await pump(t, page(), chapters: false, lang: lang, dark: dark, size: size, scale: 1.6);
        expect(t.takeException(), isNull, reason: '$lang $size');
        expect(t.getSize(daily5).height, greaterThanOrEqualTo(48));
        expect(t.getSize(lesson).height, greaterThanOrEqualTo(48));
      }
      await finish(t);
    });
  }

  testWidgets('the lesson button: the stored lesson, else the subject page, else Study', (t) async {
    await pump(t, const SkillMapPage(moduleId: _module), chapters: false);
    await t.tap(lesson);
    await wait(t);
    expect(find.text('SUBJECT $_module'), findsOneWidget);

    await t.runAsync(
      () => db
          .into(db.lessons)
          .insert(LessonsCompanion.insert(id: const Value(77), moduleId: _module, position: const Value(1), i18nJson: '{}')),
    );
    await pump(t, const SkillMapPage(moduleId: _module), chapters: false);
    await t.tap(lesson);
    await wait(t);
    expect(find.text('LESSON $_module/77'), findsOneWidget);

    await pump(t, const PlacementPage(subjectsOverride: []), chapters: false);
    await t.tap(lesson);
    await wait(t);
    expect(find.text('STUDY'), findsOneWidget);
    await finish(t);
  });
}
