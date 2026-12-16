// Founder screenshots for the games polish (9 Dec): the Night Battle card in
// each state (Home shelf look + Play tab), the Play tab, world map, level
// question (right / wrong), result, start sheet, NB lobby / countdown, live
// board. Arabic + French, 360x800 (+ text 1.3 for a few). SAMPLE data from
// games_fixtures.dart / nb_fixtures.dart (made-up usernames).
//   flutter test test_screens/games_polish_test.dart --update-goldens \
//     --dart-define=SHOT_PREFIX=after_
// writes C:/kampuslink/docs/claude/screens_games_polish/<prefix><name>_<lang>.png
// (outside the repo's tracked files: pictures are never committed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/games/world_builder.dart' show LevelMode;
import 'package:kampuslink/data/profile/live_division.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/night_battle/nb_home_card.dart';
import 'package:kampuslink/features/play/play_page.dart';
import 'package:kampuslink/features/profile/profile_page.dart' show DivisionCard;
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:kampuslink/core/theme/tokens.dart';

import 'games_fixtures.dart';
import 'nb_fixtures.dart';
import 'shot_env.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', ['assets/fonts/Cairo-Regular.ttf', 'assets/fonts/Cairo-SemiBold.ttf', 'assets/fonts/Cairo-Bold.ttf']);
  await _font('NotoSans', ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf']);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic', 'BoldItalic']),
    ('KaTeX_Math', ['Italic', 'BoldItalic']),
    ('KaTeX_AMS', ['Regular']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [for (final f in files) '$k/$fam-$f.ttf']);
  }
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

final _out = shotDir('C:/kampuslink/docs/claude/screens_games_polish');

const _names = {
  'ar': {3004: 'الرياضيات', 3002: 'العلوم الفيزيائية', 3001: 'علوم الطبيعة والحياة'},
  'fr': {3004: 'Mathématiques', 3002: 'Sciences physiques', 3001: 'Sciences de la nature et de la vie'},
};

/// Every state of the Night Battle card, as a Home "Tonight" shelf.
Widget _nbStates(String lang) {
  final t = HomeStrings(lang);
  Widget shelf(String note, Widget card) => Padding(
    padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${t.tonight} · $note', style: FType.label),
        const SizedBox(height: KSpace.xs),
        card,
      ],
    ),
  );
  return ListView(
    padding: const EdgeInsets.only(bottom: KSpace.lg),
    children: [
      shelf('countdown', NbHomeCardView(game: nbGame(subject: 'physics', bacNight: false), now: () => nbNow,
          onOpen: () {}, onRemind: (_) {})),
      shelf('last hour', NbHomeCardView(game: nbGame(subject: 'physics', bacNight: false,
          at: nbNow.add(const Duration(minutes: 42))), now: () => nbNow, onOpen: () {}, onRemind: (_) {})),
      shelf('reminder on', NbHomeCardView(game: nbGame(subject: 'physics', bacNight: false), now: () => nbNow,
          onOpen: () {}, reminded: true, reminderTime: '20:20', onRemind: (_) {})),
      shelf('live', NbHomeCardView(game: nbGame(subject: 'maths', bacNight: false,
          at: nbNow.subtract(const Duration(minutes: 2))), now: () => nbNow, onOpen: () {}, onRemind: (_) {})),
      shelf('bac night, Ramadan 22:30', NbHomeCardView(game: nbGame(at: DateTime.utc(2026, 12, 17, 21, 30)),
          now: () => nbNow, onOpen: () {}, reminderTime: '22:20', onRemind: (_) {})),
      shelf('replay (no game)', NbHomeCardView(replay: nbYesterday, now: () => nbNow, onOpen: () {})),
    ],
  );
}

Widget _play(String lang, {bool game = true}) {
  final names = _names[lang]!;
  return Scaffold(
    extendBody: true,
    body: SafeArea(
      bottom: false,
      child: PlayView(
        nightBattle: game
            ? NbHomeCardView(
                game: nbGame(subject: 'physics', bacNight: false),
                now: () => nbNow,
                onOpen: () {},
                onRemind: (_) {},
              )
            : PlayEntryTile(
                icon: Icons.nightlight_round,
                color: FhemtColors.light.night,
                title: 'Night Battle',
                onTap: () {},
              ),
        quickMatch: QuickMatch(botLevel: 12, moduleId: 3004, subjectName: names[3004]!, onPlay: () {}),
        subjects: [for (final e in names.entries) PlaySubject(moduleId: e.key, name: e.value)],
        onSubject: (_) {},
        onChallenge: () {},
        league: const DivisionCard(),
      ),
    ),
    bottomNavigationBar: FhemtNavBar(tabs: defaultShellTabs, selectedIndex: 3, onSelected: (_) {}), // Play
  );
}

/// name -> (build(lang), page (own Scaffold)?, frames to wait)
Map<String, (Widget Function(String), bool, int)> get _screens => {
  'nb_card_states': (_nbStates, false, 4),
  'play_tab': ((l) => _play(l), true, 4),
  'play_tab_no_game': ((l) => _play(l, game: false), true, 4),
  'games_map': (gamesScreens['games_map']!, false, 3),
  'games_start': (gamesScreens['games_start']!, false, 3),
  'games_classic': (gamesScreens['games_classic']!, false, 3),
  'games_classic_wrong': (gamesScreens['games_classic_wrong']!, false, 3),
  'games_boss': (gamesScreens['games_boss']!, false, 3),
  'games_result_won': (gamesScreens['games_result_won']!, false, 3),
  'games_result_lost': (gamesScreens['games_result_lost']!, false, 3),
  for (final k in ['nb_lobby', 'nb_lobby_open', 'nb_lobby_friday', 'nb_game_lobby', 'nb_question', 'nb_reveal',
      'nb_ranks', 'nb_results'])
    k: nbScreens[k]!,
};

const _x13 = {'nb_card_states', 'play_tab', 'games_classic', 'nb_lobby', 'games_result_won'};

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    for (final scale in [1.0, 1.3]) {
      for (final e in _screens.entries) {
        if (scale != 1.0 && !_x13.contains(e.key)) continue;
        final name = scale == 1.0 ? e.key : '${e.key}_x13';
        testWidgets('$name $lang', (t) async {
          t.view.physicalSize = const Size(360, 800) * 2;
          t.view.devicePixelRatio = 2;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final (build, page, wait) = e.value;
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                phase2FlagsProvider.overrideWithValue(const Phase2Flags(nightBattle: true)),
                liveDivisionProvider.overrideWith((ref) async => Division.gold),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: shotTheme(),
                locale: Locale(lang),
                supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
                localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
                home: FhemtLook(
                  forceReduceMotion: true,
                  // FhemtFrame brings its own FhemtLook: still pictures inside it too
                  child: page
                      ? build(lang)
                      : FhemtFrame(child: FhemtLook(forceReduceMotion: true, child: Scaffold(body: build(lang)))),
                ),
              ),
            ),
          );
          for (var i = 0; i < wait; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          if (e.key == 'games_classic_wrong') {
            final s = gamesSession(lang, LevelMode.classic)..answer(-2);
            final wrong = (s.items[1].correct + 1) % s.items[1].options.length;
            await t.tap(find.byType(InkWell).at(1 + wrong));
            await t.pump(const Duration(milliseconds: 600));
          }
          // nothing cut at text 1.0 and 1.3
          expect(t.takeException(), isNull);
          if (autoUpdateGoldenFiles) {
            Directory(_out).createSync(recursive: true);
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile(Uri.file('$_out/${shotName('${name}_$lang')}.png')),
            );
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 3));
        });
      }
    }
  }
}
