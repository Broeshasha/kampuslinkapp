import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/founder.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/modules/module_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_v2_study_test.dart' show FakeV2Server, v2Lesson;

/// Content V2 inside Study (docs/claude/V2_IN_STUDY.md): the module page of
/// a tester shows the V2 chapters + lessons; everybody else sees V1 exactly.
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  /// Module 3003 on the phone with two V1 lessons (ids 523, 524).
  Future<void> addV1(WidgetTester tester) => tester.runAsync(() async {
    await db
        .into(db.modules)
        .insert(
          ModulesCompanion.insert(
            id: const Value(3003),
            name: 'Chimie',
            serverVersion: const Value(1),
            localVersion: const Value(1),
          ),
        );
    final imp = BundleImporter(db);
    for (final id in [523, 524]) {
      await imp.importLesson(3003, {
        ...v2Lesson(id, title: 'V1 lesson'),
        'position': id,
        'unit': {'number': 1, 'title': 'Old chapter'},
      });
    }
  });

  FakeV2Server server() => FakeV2Server(3003, {
    'chapter_01': [v2Lesson(900001, v1: 523), v2Lesson(900002, ep: 2)],
    'chapter_02': [v2Lesson(900003, chapter: 'chapter_02', number: 2)],
  });

  Future<void> pump(
    WidgetTester tester, {
    bool enabled = true,
    ContentV2Call? call,
    bool founder = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          connectivityProvider.overrideWith((ref) => Stream.value(true)),
          appDatabaseProvider.overrideWithValue(db),
          founderToolsProvider.overrideWithValue(founder),
          contentV2EnabledProvider.overrideWithValue(enabled),
          contentV2CallProvider.overrideWithValue(enabled ? call : null),
          artManifestProvider.overrideWith((ref) async => ArtManifest.empty),
          artLoaderProvider.overrideWithValue((url) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ModulePage(moduleId: 3003),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  }

  void expectV1() {
    expect(find.text('V1 lesson 523'), findsOneWidget);
    expect(find.text('V1 lesson 524'), findsOneWidget);
    expect(find.textContaining('V2 lesson'), findsNothing);
    expect(find.byKey(const ValueKey('v2-chapter-art-3003-1')), findsNothing);
  }

  testWidgets('normal release (flag off): V1 exactly, no server call', (
    tester,
  ) async {
    await addV1(tester);
    final s = server();
    await pump(tester, enabled: false, call: s.call);
    expectV1();
    expect(s.calls, isEmpty);
    await finish(tester);
  });

  testWidgets('tester: the V2 chapters (with pictures) and lessons', (
    tester,
  ) async {
    await addV1(tester);
    final s = server();
    await pump(tester, call: s.call);
    expect(find.text('V2 lesson 900001'), findsOneWidget);
    expect(find.text('V1 lesson 523'), findsNothing);
    expect(find.byKey(const ValueKey('v2-chapter-art-3003-1')), findsOneWidget);
    expect(find.text('Chapter 1 · Chapter title 1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('V2 lesson 900002'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('V2 lesson 900003'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('v2-chapter-art-3003-2')), findsOneWidget);
    // students never see the founder chip
    expect(find.byKey(const ValueKey('v2-founder-chip')), findsNothing);
    await finish(tester);
  });

  testWidgets('V1 done -> the mapped V2 lesson shows done', (tester) async {
    await addV1(tester);
    await tester.runAsync(
      () => db
          .into(db.lessonProgress)
          .insert(
            LessonProgressCompanion.insert(
              lessonId: const Value(523),
              completed: const Value(true),
            ),
          ),
    );
    await pump(tester, call: server().call);
    expect(find.text('1 / 3 lessons'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await finish(tester);
  });

  testWidgets('founder tools: a small V2 chip in the title bar', (
    tester,
  ) async {
    await addV1(tester);
    await pump(tester, call: server().call, founder: true);
    expect(find.byKey(const ValueKey('v2-founder-chip')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('not a tester ({enabled:false}): V1 exactly', (tester) async {
    await addV1(tester);
    final s = server()..enabled = false;
    await pump(tester, call: s.call);
    expectV1();
    expect(s.calls, [(null, null)]);
    await finish(tester);
  });

  testWidgets('server error and nothing stored: V1, silently', (tester) async {
    await addV1(tester);
    final s = server()..down = true;
    await pump(tester, call: s.call);
    expectV1();
    expect(find.textContaining('Exception'), findsNothing);
    await finish(tester);
  });

  testWidgets('offline after one visit: V2 from the phone', (tester) async {
    await addV1(tester);
    final s = server();
    await pump(tester, call: s.call);
    expect(find.text('V2 lesson 900001'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    // a new app session, no network
    s.down = true;
    await pump(tester, call: s.call);
    expect(find.text('V2 lesson 900001'), findsOneWidget);
    expect(find.text('V1 lesson 523'), findsNothing);
    await finish(tester);
  });
}
