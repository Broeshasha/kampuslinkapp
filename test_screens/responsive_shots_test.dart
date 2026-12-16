// Responsive pass pictures (docs/claude/RESPONSIVE_PASS.md): the main
// screens of the REAL app (router, shell, fake servers: app_harness.dart)
// on a small phone, a big phone, a tablet and two laptops.
//
//   flutter test test_screens/responsive_shots_test.dart --update-goldens \
//     --dart-define=SHOT_PREFIX=before_      (or after_)
//
// Writes C:/kampuslink/docs/claude/responsive/<prefix><screen>_<w>x<h>[_ar].png (French;
// Arabic for a few screens). Layout errors are printed, not failed: the
// overflow check is test_screens/responsive_test.dart.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/world_builder.dart' show GameLength;
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/games/games_pages.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/games/level_sheets.dart' show LevelChoice;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_harness.dart';
import 'shot_env.dart';

const shotSizes = [
  Size(360, 640),
  Size(412, 915),
  Size(800, 1280),
  Size(1366, 768),
  Size(1920, 1080),
];

/// Screens also shot in Arabic (right to left).
const arabicToo = {'onboarding', 'home', 'lesson'};

const _flags = Phase2Flags(
  newLook: true,
  homeV2: true,
  streakV2: true,
  onboarding: true,
  nightBattle: true,
  exactReminders: true,
  worldMap: true,
  episodeCards: true,
  gameModes: true,
  smartTimers: true,
  botPersonality: true,
  channels: true,
  challenge: true,
);

final _index = File('test_screens/fixtures/channels_index.json')
    .readAsStringSync();
final _feed = File('test_screens/fixtures/feed_se_physics.json')
    .readAsStringSync();

/// Fake channels Worker + challenge Worker (sample answers only).
List<Override> _servers(SharedPreferences p, AppDatabase db) => [
  channelsRepositoryProvider.overrideWithValue(
    ChannelsRepository(
      prefs: p,
      now: () => DateTime.parse('2026-12-14T22:00:00+01:00'),
      token: () => 'tok',
      http: (method, url, headers, [b]) async => http.Response.bytes(
        utf8.encode(
          url.path.endsWith('index.json')
              ? _index
              : url.path.endsWith('feed.json')
              ? _feed
              : '{}',
        ),
        200,
      ),
    ),
  ),
  challengeRepositoryProvider.overrideWithValue(
    ChallengeRepository(
      db: db,
      quiz: QuizRepository(
        db,
        OutboxRepository(db),
        ProgressRepository(db, OutboxRepository(db)),
      ),
      prefs: p,
      token: () => 'tok',
      send: (m, u, h, [b]) async => http.Response('{}', 200),
    ),
  ),
];

/// One screen: where it starts, then what to do before the picture.
typedef ShotScreen = ({
  bool guest,
  String? start,
  Map<String, Object> prefs,
  Future<void> Function(WidgetTester t, String lang)? then,
});

ShotScreen _s({
  bool guest = true,
  String? start,
  Map<String, Object> prefs = const {},
  Future<void> Function(WidgetTester t, String lang)? then,
}) => (guest: guest, start: start, prefs: prefs, then: then);

final Map<String, ShotScreen> shotScreens = {
  'onboarding': _s(guest: false),
  'signin': _s(
    guest: false,
    then: (t, lang) async {
      final link = find.text(FhemtStrings(lang).haveAccountSignIn);
      if (link.evaluate().isNotEmpty) {
        await t.tap(link.first, warnIfMissed: false);
        await settleApp(t);
      }
    },
  ),
  'home': _s(),
  'study': _s(start: '/modules'),
  'subject': _s(start: '/modules/$svt'),
  'lesson': _s(start: '/modules/$svt/lesson/502'),
  'play': _s(start: '/play'),
  'reels': _s(start: '/reels'),
  'cards': _s(
    then: (t, lang) async {
      final nav = Navigator.of(
        t.element(find.byType(Scaffold).first),
        rootNavigator: true,
      );
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const EpisodeCardsPage(moduleId: svt, lessonId: 501),
          ),
        ),
      );
      await settleApp(t, n: 20);
    },
  ),
  'game': _s(
    then: (t, lang) async {
      final c = ProviderScope.containerOf(
        t.element(find.byType(Scaffold).first),
      );
      final module = await t.runAsync(
        () => c.read(gameModuleProvider((svt, lang)).future),
      );
      final nav = Navigator.of(
        t.element(find.byType(Scaffold).first),
        rootNavigator: true,
      );
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => LevelPlayPage(
              module: module!,
              world: module.worlds.first,
              spec: module.worlds.first.levels.first,
              choice: const LevelChoice(
                length: GameLength.normal,
                botLevel: 12,
              ),
              random: math.Random(7), // the same questions every run (goldens)
            ),
          ),
        ),
      );
      await settleApp(t, n: 12);
    },
  ),
  'channels': _s(
    start: '/channels',
    prefs: {
      myChannelsKey: jsonEncode({'se-physics': true}),
    },
  ),
  'challenge': _s(start: '/challenge/new'),
  'nb_lobby': _s(
    then: (t, lang) async {
      unawaited(harnessRouter(t).push('/nb'));
      await settleApp(t);
    },
  ),
  'me': _s(start: '/profile'),
  'settings': _s(start: '/profile/settings'),
};

String sizeName(Size s) => '${s.width.toInt()}x${s.height.toInt()}';

/// Pumps [name] at [size] in [lang]; returns what to close.
Future<(AppDatabase, Completer<Uint8List>)> pumpShotScreen(
  WidgetTester t,
  String name,
  Size size,
  String lang, {
  bool nbTonight = true,
  List<Override> extra = const [],
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final sc = shotScreens[name]!;
  final r = await pumpHarnessApp(
    t,
    lang: lang,
    guest: sc.guest,
    start: sc.start,
    flags: _flags,
    prefs: sc.prefs,
    nbTonight: nbTonight,
    // a guest gets the flags from the harness; onboarding needs them too
    extra: (p, db) => [
      ..._servers(p, db),
      if (!sc.guest) phase2FlagsProvider.overrideWithValue(_flags),
      ...extra,
    ],
  );
  await sc.then?.call(t, lang);
  await settleApp(t, n: 6);
  return r;
}

void main() {
  setUpAll(loadShotFonts);
  final out = shotDir('C:/kampuslink/docs/claude/responsive');
  final problems = <String>[];

  for (final name in shotScreens.keys) {
    for (final lang in ['fr', if (arabicToo.contains(name)) 'ar']) {
      for (final size in shotSizes) {
        final file =
            '${shotName('${name}_${sizeName(size)}')}${lang == 'ar' ? '_ar' : ''}';
        testWidgets('shot $file', (t) async {
          final errors = <String>[];
          final before = FlutterError.onError;
          FlutterError.onError = (d) =>
              errors.add(d.exceptionAsString().split('\n').first);
          try {
            final (db, hang) = await pumpShotScreen(t, name, size, lang);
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
  }

  tearDownAll(() {
    // ignore: avoid_print
    print(
      'SHOTS: ${problems.isEmpty ? 'no layout errors' : '${problems.length} layout errors:\n  ${problems.join('\n  ')}'}',
    );
  });
}
