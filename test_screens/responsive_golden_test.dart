// Responsive goldens (docs/claude/RESPONSIVE_PASS.md): key screens of the
// REAL app at a phone (412x915) and a laptop (1366x768), so a stretched
// laptop layout (or a changed phone layout) never comes back unnoticed.
//
//   flutter test test_screens/responsive_golden_test.dart
//   flutter test test_screens/responsive_golden_test.dart --update-goldens   (intended change)
//
// Pictures: test_screens/goldens/responsive/<screen>_<w>x<h>.png (French).
// No Night Battle in these goldens (its Home card depends on the time of day).
// A small tolerance (2 % of the pixels) absorbs clock texts (Night Battle
// countdown, today's date); a layout change moves far more than that.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/games/world_builder.dart' show LevelMode;
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

import 'app_harness.dart';
import 'games_fixtures.dart';
import 'responsive_shots_test.dart' as shots;

const goldenScreens = [
  'onboarding',
  'home',
  'lesson',
  'reels',
  'cards',
  'game',
  'me',
  'settings',
];
const goldenSizes = [Size(412, 915), Size(1366, 768)];

class _Tolerant extends LocalFileComparator {
  _Tolerant(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (result.passed || result.diffPercent <= 0.02) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

void main() {
  setUpAll(() async {
    await loadShotFonts();
    final now = goldenFileComparator;
    if (now is LocalFileComparator) {
      goldenFileComparator = _Tolerant(
        Uri.parse('${now.basedir}responsive_golden_test.dart'),
      );
    }
  });

  for (final name in goldenScreens) {
    for (final size in goldenSizes) {
      final file = '${name}_${shots.sizeName(size)}';
      testWidgets('golden $file', (t) async {
        if (name == 'game') {
          // the level game as LevelPlayPage frames it, with a seeded session
          // (the real page draws new questions every play)
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await t.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              locale: const Locale('fr'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FhemtFrame(
                phone: true,
                child: Scaffold(
                  body: LevelGameView(
                    session: gamesSession('fr', LevelMode.classic),
                    accent: FhemtColors.light.chapter(FSubject.svt, 1),
                    botName: GamesStrings('fr').botName(24),
                    botLevel: 24,
                    onFinished: (_) {},
                    onLeave: () {},
                  ),
                ),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 600));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/responsive/$file.png'),
          );
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 3));
          return;
        }
        final (db, hang) = await shots.pumpShotScreen(
          t,
          name,
          size,
          'fr',
          // no Night Battle tonight: «Ce soir» would come and go with the clock
          nbTonight: false,
        );
        await expectLater(
          find.byType(MaterialApp).first,
          matchesGoldenFile('goldens/responsive/$file.png'),
        );
        await closeHarnessApp(t, db: db, hang: hang);
      });
    }
  }
}
