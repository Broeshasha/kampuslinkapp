// Founder screenshots of the REAL app pages for build 16 (not the design
// gallery), Arabic, French and English, 360x800 dp, text size 1.0; the main
// screens again at text size 1.3 (<name>_<lang>_x13.png). The whole app (router, shell,
// 4-tab bar) is pumped with a guest student on the bac SE track; the server,
// the CDN and the Home Worker are faked (never the real network). Content:
// the reviewed SVT chapter 2 items (fixtures/games_svt_ch2.json) and a
// small English module (shape of v1/m/3007). Night Battle time, streak and
// Home slides are SAMPLE values (nothing here is shown to students).
//
//   flutter test test_screens/v16_screens_test.dart --update-goldens
//
// Writes docs/claude/screens_v16/NN_<name>_<lang>[_x13].png.


import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:flutter_test/flutter_test.dart' as flutter_test show testWidgets;
import 'package:go_router/go_router.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/games/games_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

import 'app_harness.dart';
import 'games_fixtures.dart';
import 'nb_fixtures.dart' show nbScreens;

const _out = '../docs/claude/screens_v16';

/// Text size of the current pass (1.0, or 1.3 for the _x13 shots).
double _scale = 1;

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(720, 1600);
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = _scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Screens shot again at text size 1.3 (founder 5 Dec).
const _x13 = {
  '03 home',
  '09-10 bot game',
  '11 result',
  '13 nb lobby',
  '14 profile',
  '15 reels',
  '18 me settings',
  '19 nb board',
};

GoRouter _router(WidgetTester t) => harnessRouter(t);

void main() {
  setUpAll(loadShotFonts);

  for (final (x13, lang) in [
    for (final x in [false, true])
      for (final l in ['ar', 'fr', 'en']) (x, l),
  ]) {
    final sfx = x13 ? '_x13' : '';
    Future<void> shot(WidgetTester t, String name) => expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('$_out/${name}_$lang$sfx.png'),
    );

    /// One screen; in the 1.3 pass only the [_x13] screens.
    void testWidgets(String name, Future<void> Function(WidgetTester) body) {
      if (x13 && !_x13.contains(name.substring(0, name.lastIndexOf(' ')))) {
        return;
      }
      flutter_test.testWidgets('$name${x13 ? ' x1.3' : ''}', (t) async {
        _scale = x13 ? 1.3 : 1.0;
        await body(t);
      });
    }

    Future<void> close(WidgetTester t, {AppDatabase? db, Completer<Uint8List>? hang}) =>
        closeHarnessApp(t, db: db, hang: hang);

    /// The whole app; [guest] = signed in as a guest bac SE student.
    Future<(AppDatabase, Completer<Uint8List>)> app(
      WidgetTester t, {
      bool guest = true,
      String? start,
    }) {
      _phone(t);
      return pumpHarnessApp(t, lang: lang, guest: guest, start: start);
    }

    Future<void> openPlay(WidgetTester t, int module) async {
      _router(t).go('/modules/$module');
      await settleApp(t);
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await settleApp(t, n: 20);
    }

    // 1 + 2: first screen and the sign-in screen behind its link
    testWidgets('01-02 onboarding $lang', (t) async {
      final (db, hang) = await app(t, guest: false);
      await shot(t, '01_onboarding_start');
      await t.tap(find.text(FhemtStrings(lang).haveAccountSignIn));
      await settleApp(t);
      await shot(t, '02_signin');
      await close(t, db: db, hang: hang);
    });

    // 3 + 17a: Home with the tab bar
    testWidgets('03 home $lang', (t) async {
      final (db, hang) = await app(t);
      await shot(t, '03_home');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await settleApp(t, n: 6);
      await shot(t, '03b_home_scrolled');
      await close(t, db: db, hang: hang);
    });

    testWidgets('04 study $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules');
      await shot(t, '04_study_modules');
      await close(t, db: db, hang: hang);
    });

    testWidgets('05-06 svt $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules/$svt');
      await shot(t, '05_subject_lessons');
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await settleApp(t, n: 20);
      await shot(t, '06_subject_play_map');
      await close(t, db: db, hang: hang);
    });

    testWidgets('07 english play $lang', (t) async {
      final (db, hang) = await app(t);
      await openPlay(t, english);
      await shot(t, '07_english_play_map');
      await close(t, db: db, hang: hang);
    });

    testWidgets('08 no games $lang', (t) async {
      final (db, hang) = await app(t);
      await openPlay(t, philosophy);
      await shot(t, '08_no_games_soon');
      await close(t, db: db, hang: hang);
    });

    testWidgets('16 slow $lang', (t) async {
      final (db, hang) = await app(t);
      _router(t).go('/modules/$physics');
      await settleApp(t);
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await settleApp(t, n: 4);
      await t.pump(const Duration(seconds: 6));
      await t.pump(const Duration(milliseconds: 300));
      await shot(t, '16_slow_try_again');
      await close(t, db: db, hang: hang);
    });

    testWidgets('12 episode cards $lang', (t) async {
      final (db, hang) = await app(t);
      final nav = Navigator.of(t.element(find.byType(Scaffold).first), rootNavigator: true);
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const EpisodeCardsPage(moduleId: svt, lessonId: 501),
          ),
        ),
      );
      await settleApp(t, n: 20);
      await shot(t, '12a_episode_card_front');
      await t.tap(find.text(GamesStrings(lang).tapToFlip));
      await t.pump(const Duration(milliseconds: 300));
      await settleApp(t, n: 8);
      await shot(t, '12b_episode_card_back');
      await close(t, db: db, hang: hang);
    });

    testWidgets('13 nb lobby $lang', (t) async {
      final (db, hang) = await app(t);
      unawaited(_router(t).push('/nb'));
      await settleApp(t);
      await shot(t, '13_nb_lobby');
      await close(t, db: db, hang: hang);
    });

    testWidgets('14 profile $lang', (t) async {
      // the guest card's Row overflows (lib/features/profile/guest_save.dart):
      // logged, not failed, so the pictures still get made
      final errors = <String>[];
      final before = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      addTearDown(() => FlutterError.onError = before);
      final (db, hang) = await app(t, start: '/profile');
      await shot(t, '14_profile_guest');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await settleApp(t, n: 6);
      await shot(t, '14b_profile_scrolled');
      FlutterError.onError = before;
      for (final e in errors.toSet()) {
        debugPrint('14 profile $lang: $e');
      }
      await close(t, db: db, hang: hang);
    });

    testWidgets('18 me settings $lang', (t) async {
      final (db, hang) = await app(t, start: '/profile/settings');
      await settleApp(t, n: 6);
      await shot(t, '18_me_settings');
      await close(t, db: db, hang: hang);
    });

    testWidgets('15 reels $lang', (t) async {
      final (db, hang) = await app(t, start: '/reels');
      await settleApp(t, n: 10);
      await shot(t, '15_reels');
      await close(t, db: db, hang: hang);
    });

    testWidgets('17 lesson no tab bar $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules/$svt/lesson/502');
      await settleApp(t, n: 10);
      await shot(t, '17_lesson_no_navbar');
      await close(t, db: db, hang: hang);
    });

    // 9-11: the level game (the real LevelGameView / LevelResultView, as
    // LevelPage builds them) with the reviewed SVT items.
    Widget game(Widget body) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: FhemtFrame(child: Scaffold(body: body)),
    );

    testWidgets('09-10 bot game $lang', (t) async {
      _phone(t);
      final g = GamesStrings(lang);
      final s = gamesSession(lang, LevelMode.classic);
      await t.pumpWidget(
        game(
          LevelGameView(
            session: s,
            accent: FhemtColors.light.chapter(FSubject.svt, 1),
            botName: g.botName(24),
            botLevel: 24,
            botLine: g.botHello(GameBot.tier(24), respectful: false),
            botTalks: true,
            onFinished: (_) {},
            onLeave: () {},
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text(g.botThinking), findsOneWidget);
      await shot(t, '09_bot_thinking');
      final delay = s.bot!.seconds[0];
      await t.pump(Duration(milliseconds: (delay * 1000).round() + 100));
      expect(find.text(g.botAnswered), findsOneWidget);
      final wrong = (s.items[0].correct + 1) % s.items[0].options.length;
      // Arabic options may carry LRI/PDI marks (chemical formulas): match without them
      final label = s.items[0].options[wrong];
      await t.tap(
        find.byWidgetPredicate((w) =>
            w is RichText &&
            w.text.toPlainText().replaceAll(RegExp('[\u2066-\u2069]'), '') == label).first,
      );
      await t.pump(const Duration(milliseconds: 400));
      await shot(t, '10_bot_answered_line');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('11 result $lang', (t) async {
      _phone(t);
      await t.pumpWidget(game(gamesResult(lang)));
      await t.pump(const Duration(milliseconds: 1500));
      await shot(t, '11_level_result');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    // 19: the Night Battle board in game (a question, then the ranks after
    // the reveal). SAMPLE session from nb_fixtures.dart (made-up names).
    testWidgets('19 nb board $lang', (t) async {
      _phone(t);
      for (final (key, name) in [
        ('nb_question', '19a_nb_board_question'),
        ('nb_ranks', '19b_nb_board_ranks'),
      ]) {
        final (build, page, wait) = nbScreens[key]!;
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page ? build(lang) : FhemtFrame(child: Scaffold(body: build(lang))),
          ),
        );
        for (var i = 0; i < wait; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await shot(t, name);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      }
    });
  }
}
