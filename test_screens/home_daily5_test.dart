// Founder screenshots of the REAL new Home + «تحدي اليوم» (job 3), Arabic and
// French, 360x780. Server and CDN are faked; the questions are a public CDN
// file (fixtures/starter_se.json used as today's set).
//
//   flutter test test_screens/home_daily5_test.dart --update-goldens
//
// Writes docs/claude/screens/job3_<step>_<lang>.png (and job7_* for the unlock stages).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/motivation/motivation_providers.dart' show bacReadinessProvider;
import 'package:kampuslink/data/profile/live_division.dart';
import 'package:kampuslink/data/profile/study_level.dart' show visibleModulesProvider;
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/daily5/daily5_page.dart';
import 'package:kampuslink/features/daily5/fhemt_home_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/streak.dart' show StreakFlame;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ]);
  await _font('NotoSans', [
    'assets/fonts/NotoSans-Regular.ttf',
    'assets/fonts/NotoSans-Bold.ttf',
  ]);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  // maths (flutter_math_fork's KaTeX fonts)
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic', 'BoldItalic']),
    ('KaTeX_Math', ['Italic', 'BoldItalic']),
    ('KaTeX_AMS', ['Regular']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
    ('KaTeX_Size3', ['Regular']),
    ('KaTeX_Size4', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [
      for (final f in files) '$k/$fam-$f.ttf',
    ]);
  }
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

class _Outbox implements OutboxRepository {
  @override
  Future<String> enqueue(
    String kind,
    Map<String, Object?> payload, {
    String? replaceKey,
  }) async => 'op';

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Sample streak for the pictures (a student 6 days in, 3/5 answers today).
class _Stage extends UnlockController {
  _Stage(this.n);
  final int n;
  @override
  UnlockState build() => UnlockState(stage: n);
}

class _Streak extends StreakController {
  @override
  Future<StreakInfo?> build() async => StreakInfo.fromJson({
    'rule': 'qualify',
    'current': 6,
    'today': {'answers': 3, 'need_answers': 5, 'done': false},
    'freezes': 2,
    'next_milestone': 7,
    'week': [
      for (final s in [
        'done',
        'freeze',
        'today',
        'future',
        'future',
        'future',
        'future',
      ])
        {'state': s},
    ],
  });

  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(_loadFonts);
  final file = File('test_screens/fixtures/starter_se.json').readAsBytesSync();

  for (final lang in ['ar', 'fr']) {
    Future<void> run(
      WidgetTester t,
      Widget page,
      Map<String, Object> prefsValues, {
      int? stage,
    }) async {
      t.view.physicalSize = const Size(360 * 2, 780 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // test_screens/ is not test/: the analyzer does not see a test here
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues(prefsValues);
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            bacStreamProvider.overrideWithValue('se'),
            streakProvider.overrideWith(_Streak.new),
            if (stage != null) ...[
              unlockProvider.overrideWith(() => _Stage(stage)),
              phase2FlagsProvider.overrideWithValue(
                const Phase2Flags(
                  homeV2: true,
                  channels: true,
                  challenge: true,
                ),
              ),
            ],
            // Home v2: the phone's Study data / readiness / art (no database here)
            visibleModulesProvider.overrideWithValue(const AsyncData([])),
            bacReadinessProvider.overrideWith((ref) async => const []),
            liveDivisionProvider.overrideWith((ref) async => null),
            artManifestProvider.overrideWith((ref) async => ArtManifest.empty),
            // never the real network: Home falls back to its offline copy / default
            homeFetchProvider.overrideWithValue(
              (u, h) async => throw Exception('offline'),
            ),
            coreLoopRepositoryProvider.overrideWithValue(
              CoreLoopRepository(
                outbox: _Outbox(),
                now: () => DateTime.utc(2026, 12, 15, 17),
                fetch: (_) async => file,
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page,
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(WidgetTester t, String step) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../docs/claude/screens/${step.startsWith('job7') ? step : 'job3_$step'}_$lang.png',
      ),
    );

    testWidgets('job3 home $lang', (t) async {
      await run(t, const FhemtHomePage(), {});
      await shot(t, '1-home');
      await t.tap(find.byType(StreakFlame).first);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await shot(t, '2-streak-sheet');
    });

    testWidgets('job3 daily5 $lang', (t) async {
      final day = '2026-12-15';
      await run(t, const Daily5Page(), {
        daily5ProgressKey: jsonEncode({
          'day': day,
          'answers': [0, 1],
        }),
      });
      await shot(t, '3-daily5-resumed-q3');
    });

    testWidgets('job3 done $lang', (t) async {
      await run(t, const Daily5Page(), {
        daily5ProgressKey: jsonEncode({
          'day': '2026-12-15',
          'answers': [0, 0, 0, 0, 1],
          'done': true,
          'score': 4,
        }),
      });
      await t.pump(const Duration(milliseconds: 1500));
      await shot(t, '4-daily5-done');
    });

    for (final st in const [1, 3]) {
      testWidgets('job7 home stage $st $lang', (t) async {
        await run(t, const FhemtHomePage(), {}, stage: st);
        await shot(t, 'job7-stage$st');
      });
    }
  }
}
