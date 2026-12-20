// Founder 20 Dec: videos are OFF for launch. The ONE build ships the video
// code, but the CDN has NO catalog and v2/video/config.json = {"videos":"off"}.
// This test proves that in that state: no video tile anywhere (Home, Study
// chapter, "Watch why"), the Reels tab = the swipe cards, no player is
// created, and the only network read is the switch file itself.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart' show visibleModulesProvider, visibleModuleIdsProvider;
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reels/reels_source.dart';
import 'package:kampuslink/data/video/video_providers.dart';
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/features/video/video_feed.dart' show VideoFeedView;
import 'package:kampuslink/features/video/video_pages.dart';
import 'package:kampuslink/features/video/video_player_pool.dart' show videoControllerFactoryProvider;
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _card = FlashReel(cardId: 11, moduleId: 3013, lessonId: 5, front: 'Front', back: 'Back', language: 'en');

class _Fixed implements ReelFeedSource {
  @override
  Future<List<Reel>> load(String lang) async => const [_card];
}

/// [switchBody] null = config.json missing (404). Catalogs: always 404.
Future<(List<String> reads, int Function() players)> _pump(WidgetTester tester, Widget home, {String? switchBody}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final reads = <String>[];
  var players = 0;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        visibleModulesProvider.overrideWithValue(const AsyncData([])),
        visibleModuleIdsProvider.overrideWithValue(const {3011, 3012, 3013}),
        reelFeedSourceProvider.overrideWithValue(_Fixed()),
        videoFetchProvider.overrideWithValue((path) async {
          reads.add(path);
          if (path == videoSwitchPath && switchBody != null) return (status: 200, body: switchBody);
          return (status: 404, body: '');
        }),
        videoControllerFactoryProvider.overrideWithValue((url, cc) {
          players++;
          throw StateError('no player may be created while videos are off');
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return (reads, () => players);
}

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox()); // disposes the switch timer
  await tester.pump();
}

const _tiles = Scaffold(
  body: Column(
    children: [
      HomeVideoCard(),
      ChapterVideoCard(moduleId: 3013, chapter: 1),
      WatchWhyButton(misconception: 'MC-SVT-002', moduleId: 3013),
    ],
  ),
);

void main() {
  for (final (name, body) in [('config "off"', '{"videos":"off"}'), ('config missing', null)]) {
    group('videos off for launch, no catalog, $name', () {
      testWidgets('no video tile on Home, Study chapter, Watch why', (tester) async {
        final (reads, players) = await _pump(tester, _tiles, switchBody: body);
        for (final k in ['home-video-card', 'chapter-video-3013-1', 'video-watch-why']) {
          expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
        }
        expect(find.byType(InkWell), findsNothing); // nothing tappable at all
        expect(players(), 0);
        if (body != null) expect(reads, [videoSwitchPath]); // no catalog reads, no video files
        expect(reads.where((p) => p.endsWith('.mp4') || p.endsWith('.vtt')), isEmpty);
        await _end(tester);
      });

      testWidgets('the Reels tab = the swipe cards, no player', (tester) async {
        final (reads, players) = await _pump(tester, const ReelsTabPage(), switchBody: body);
        expect(find.byType(ReelsPage), findsOneWidget);
        expect(find.byType(VideoFeedView), findsNothing);
        expect(find.byKey(const ValueKey('video-cards-chip')), findsNothing);
        expect(players(), 0);
        if (body != null) expect(reads, [videoSwitchPath]);
        expect(reads.where((p) => p.endsWith('.mp4') || p.endsWith('.vtt')), isEmpty);
        await _end(tester);
      });
    });
  }
}
