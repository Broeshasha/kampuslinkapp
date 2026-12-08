import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reels/reels_source.dart';
import 'package:kampuslink/data/resume/resume_store.dart';
import 'package:kampuslink/features/play/resume_bar.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t0 = DateTime(2026, 12, 8, 18);

ResumeItem _lesson({int lesson = 5}) => ResumeItem(
  kind: ResumeKind.lesson,
  moduleId: 3001,
  lessonId: lesson,
  title: 'Les suites',
  at: _t0,
);

Future<ProviderContainer> _container([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(p),
      visibleModulesProvider.overrideWithValue(const AsyncData([])),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => ResumeController.now = () => _t0);
  tearDown(() => ResumeController.now = DateTime.now);

  group('resume store', () {
    test('nothing stored = no bar', () async {
      final c = await _container();
      expect(c.read(resumeProvider), isNull);
    });

    test('started -> kept on the phone; finished -> gone', () async {
      final c = await _container();
      await c.read(resumeProvider.notifier).started(_lesson());
      expect(c.read(resumeProvider)?.lessonId, 5);
      final p = c.read(sharedPrefsProvider);
      expect(p.getString(resumeKey), isNotNull);
      // another lesson finished: the record stays
      await c.read(resumeProvider.notifier).finished(_lesson(lesson: 6));
      expect(c.read(resumeProvider)?.lessonId, 5);
      await c.read(resumeProvider.notifier).finished(_lesson());
      expect(c.read(resumeProvider), isNull);
      expect(p.getString(resumeKey), isNull);
    });

    test('a new start replaces the last one; dismiss clears it', () async {
      final c = await _container();
      final n = c.read(resumeProvider.notifier);
      await n.started(_lesson());
      await n.started(
        ResumeItem(
          kind: ResumeKind.cards,
          moduleId: 3001,
          lessons: const [5, 6],
          at: _t0,
        ),
      );
      expect(c.read(resumeProvider)?.kind, ResumeKind.cards);
      await n.moved(c.read(resumeProvider)!, 4);
      expect(c.read(resumeProvider)?.index, 4);
      await n.dismiss();
      expect(c.read(resumeProvider), isNull);
    });

    test('read back after a restart; old or broken records ignored', () async {
      final fresh = jsonEncode(_lesson().toJson());
      expect(
        (await _container({resumeKey: fresh})).read(resumeProvider)?.title,
        'Les suites',
      );
      final old = jsonEncode(
        ResumeItem(
          kind: ResumeKind.lesson,
          moduleId: 3001,
          lessonId: 5,
          at: _t0.subtract(const Duration(days: 8)),
        ).toJson(),
      );
      expect((await _container({resumeKey: old})).read(resumeProvider), isNull);
      expect(
        (await _container({resumeKey: '{bad'})).read(resumeProvider),
        isNull,
      );
      // a lesson record without a lesson cannot be resumed
      expect(
        (await _container({
          resumeKey: '{"k":"lesson","m":3001,"at":1}',
        })).read(resumeProvider),
        isNull,
      );
    });
  });

  test('ReelScope route round trip', () {
    const s = ReelScope(moduleId: 3001, lessons: [5, 6]);
    final uri = Uri.parse(s.route(start: 3));
    expect(uri.path, '/reels');
    expect(ReelScope.fromQuery(uri.queryParameters), s);
    expect(uri.queryParameters['start'], '3');
    expect(ReelScope.fromQuery(const {}), isNull);
    expect(
      ReelScope.fromQuery(const {'module': '3001'}),
      const ReelScope(moduleId: 3001),
    );
  });

  group('resume bar', () {
    Future<ProviderContainer> pump(WidgetTester t, {double scale = 1}) async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(p),
            appDatabaseProvider.overrideWithValue(db),
            visibleModulesProvider.overrideWithValue(const AsyncData([])),
          ],
          child: MaterialApp(
            theme: FhemtTheme.light(),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ResumeBar())),
          ),
        ),
      );
      return ProviderScope.containerOf(t.element(find.byType(ResumeBar)));
    }

    testWidgets('hidden when there is nothing to resume', (t) async {
      await pump(t);
      expect(find.byKey(const ValueKey('resume-bar')), findsNothing);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('shown with the item; one tap on × hides it (text x$scale)', (
        t,
      ) async {
        final c = await pump(t, scale: scale);
        await c.read(resumeProvider.notifier).started(_lesson());
        await t.pump();
        expect(find.byKey(const ValueKey('resume-bar')), findsOneWidget);
        expect(find.text('Les suites'), findsOneWidget);
        expect(t.takeException(), isNull);
        final x = find.byKey(const ValueKey('resume-dismiss'));
        expect(t.getSize(x).height, greaterThanOrEqualTo(48));
        await t.tap(x);
        await t.pump();
        expect(find.byKey(const ValueKey('resume-bar')), findsNothing);
        expect(c.read(resumeProvider), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  });
}
