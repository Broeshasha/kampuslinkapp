// Navigation V2 pictures (docs/claude/NAV_V2.md): Home (avatar), the
// Reels tab, Play, the opened profile and the 30-card checkpoint, on a phone
// (412x915) and a laptop (1366x768), French. The REAL app (router, shell,
// fake servers: app_harness.dart). The same file made the BEFORE pictures
// (old build: Me tab, Reels full-screen page, hard stop at 30).
//
//   flutter test test_screens/nav_v2_shots_test.dart --update-goldens \
//     --dart-define=SHOT_OUT=C:/kampuslink/docs/claude/screens_nav/after
//
// Pictures only with --update-goldens; layout errors are printed.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/reels/reels_source.dart';

import 'app_harness.dart';
import 'responsive_shots_test.dart' show pumpShotScreen, sizeName;
import 'shot_env.dart';

const _sizes = [Size(412, 915), Size(1366, 768)];

/// 40 SAMPLE cards + 12 questions (made-up text, pictures only), mixed by
/// the app's own rule (so its cap applies).
class _BigFeed implements ReelFeedSource {
  @override
  Future<List<Reel>> load(String lang) async => mixReels(
    [
      for (var i = 1; i <= 40; i++)
        FlashReel(
          cardId: 9000 + i,
          moduleId: svt,
          lessonId: 501,
          front:
              'Carte exemple $i : quel organite fait la synthèse des protéines ?',
          back: 'Le ribosome.',
          language: 'fr',
        ),
    ],
    [
      for (var i = 1; i <= 12; i++)
        QuestionReel(
          questionId: 9100 + i,
          moduleId: svt,
          lessonId: 501,
          prompt: 'Question exemple $i : où a lieu la traduction ?',
          options: const [
            'Dans le cytoplasme',
            'Dans le noyau',
            'Dans la vacuole',
          ],
          correct: 0,
          explanation: 'La traduction se fait sur les ribosomes du cytoplasme.',
          language: 'fr',
        ),
    ],
  );
}

Future<void> _openReels(WidgetTester t) async {
  // the Reels tab when the build has one, else the old full-screen page
  final tab = find.byIcon(Icons.video_library_outlined);
  if (tab.evaluate().isNotEmpty) {
    await t.tap(tab.first, warnIfMissed: false);
  } else {
    unawaited(harnessRouter(t).push('/reels'));
  }
  await settleApp(t, n: 10);
}

Future<void> _openProfile(WidgetTester t) async {
  final avatar = find.byKey(const ValueKey('home-avatar'));
  final shell = find.byKey(const ValueKey('shell-avatar'));
  if (avatar.evaluate().isNotEmpty) {
    await t.tap(avatar.first, warnIfMissed: false);
  } else if (shell.evaluate().isNotEmpty) {
    await t.tap(shell.first, warnIfMissed: false);
  } else {
    harnessRouter(t).go('/profile'); // the old Me tab
  }
  await settleApp(t, n: 10);
}

Future<void> _checkpoint(WidgetTester t) async {
  final c = ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
  c.invalidate(reelsProvider);
  unawaited(harnessRouter(t).push('/reels?start=29'));
  await settleApp(t, n: 10);
  // one swipe up: card 30 -> the next page (old build: the end)
  await t.fling(
    find.byKey(const ValueKey('reels-pager')).last,
    const Offset(0, -500),
    1500,
    warnIfMissed: false,
  );
  await settleApp(t, n: 12);
}

final Map<String, Future<void> Function(WidgetTester t)> _screens = {
  'home': (t) async {},
  'reels': _openReels,
  'play': (t) async {
    harnessRouter(t).go('/play');
    await settleApp(t, n: 8);
  },
  'profile': _openProfile,
  'checkpoint': _checkpoint,
};

void main() {
  setUpAll(loadShotFonts);
  final out = shotDir('C:/kampuslink/docs/claude/screens_nav/after');
  final problems = <String>[];
  for (final name in _screens.keys) {
    for (final size in _sizes) {
      final file = shotName('${name}_${sizeName(size)}');
      testWidgets('nav shot $file', (t) async {
        final errors = <String>[];
        final before = FlutterError.onError;
        FlutterError.onError = (d) =>
            errors.add(d.exceptionAsString().split('\n').first);
        try {
          final (
            AppDatabase db,
            Completer<Uint8List> hang,
          ) = await pumpShotScreen(
            t,
            'home',
            size,
            'fr',
            nbTonight: false,
            extra: [reelFeedSourceProvider.overrideWithValue(_BigFeed())],
          );
          await _screens[name]!(t);
          if (autoUpdateGoldenFiles) {
            await expectLater(
              find.byType(MaterialApp).first,
              matchesGoldenFile('$out/$file.png'),
            );
          }
          await closeHarnessApp(t, db: db, hang: hang);
        } finally {
          FlutterError.onError = before;
        }
        for (final e in errors.toSet()) {
          problems.add('$file: $e');
        }
      });
    }
  }
  tearDownAll(() {
    // ignore: avoid_print
    print(
      'NAV SHOTS: ${problems.isEmpty ? 'no layout errors' : '${problems.length} layout errors:\n  ${problems.join('\n  ')}'}',
    );
  });
}
