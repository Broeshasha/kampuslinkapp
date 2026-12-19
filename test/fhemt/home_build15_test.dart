// Founder's phone test of build 1.4.1 (15), Home + episode cards:
// 8 hero = biggest thing, 40 % high, auto-slide, dots, text never cut;
// 9 slim «Continue»; 10 Night Battle «Remind me» on Home; 11 Daily 5
// reminder time on Home; 20 flash cards say «Tap to see the answer».
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/features/night_battle/nb_home_card.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_remind.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/reminders/exact_ask.dart';
import 'package:kampuslink/features/reminders/notif_permission.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show notifV2Provider;
import 'package:kampuslink/features/reminders/reminder_slot_prompt.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/home/spotlight.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 15, 17, 40);

Widget _wrap(
  Widget child, {
  String lang = 'en',
  double scale = 1,
  bool reduceMotion = true,
}) => MaterialApp(
  theme: FhemtTheme.dark(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: c!,
  ),
  home: FhemtLook(
    forceReduceMotion: reduceMotion,
    child: Scaffold(body: child),
  ),
);

/// The app's real fonts (the test font draws every letter as a wide box,
/// so "is the line cut?" is only meaningful with Cairo / Noto).
Future<void> _loadFonts() async {
  Future<void> font(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final a in assets) {
      loader.addFont(rootBundle.load(a));
    }
    await loader.load();
  }

  await font('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ]);
  await font('NotoSans', [
    'assets/fonts/NotoSans-Regular.ttf',
    'assets/fonts/NotoSans-Bold.ttf',
  ]);
}

void _phone(WidgetTester t, {double w = 360, double h = 800}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

const _bot = SpotSlide(
  id: 'g_bot',
  type: SpotType.playBot,
  params: {'level': 34, 'module': 3002},
);

SpotSlide _nbSlide(DateTime startsAt) => SpotSlide(
  id: 'g_nb_x',
  type: SpotType.nightBattle,
  params: const {'title': 'Physics'},
  action: '/nb',
  startsAt: startsAt,
  endsAt: startsAt.add(const Duration(minutes: 30)),
);

/// 13 Dec 2026, 18:00 Algiers; tonight's game at 20:30 Algiers.
final _nbNow = DateTime.utc(2026, 12, 13, 17);

/// Notifications already allowed on this phone (no Android dialog in tests).
class _Allowed implements NotifPermission {
  @override
  Future<bool?> allowed() async => true;
  @override
  Future<bool> request() async => true;
  @override
  Future<void> openSettings() async {}
}
final _nbStart = DateTime.utc(2026, 12, 13, 19, 30);
NbGame _game({DateTime? at}) => NbGame(
  id: 'nb-2026-12-13-se',
  streams: const ['se'],
  subject: 'physics',
  startsAt: at ?? _nbStart,
  n: 15,
);

void main() {
  setUpAll(_loadFonts);
  group('hero spotlight (8)', () {
    test('about 30 % of the screen, clamped (compact, 6 Dec)', () {
      expect(SpotlightCarousel.heightFor(800, 1), 240);
      expect(SpotlightCarousel.heightFor(500, 1), 200);
      expect(SpotlightCarousel.heightFor(2000, 1), 360);
      expect(SpotlightCarousel.heightFor(800, 1.3), closeTo(276, 0.1));
    });

    testWidgets('full width, compact height at 360x800', (t) async {
      _phone(t);
      await t.pumpWidget(
        _wrap(SpotlightCarousel(slides: const [_bot, _bot], now: _now)),
      );
      final pages = t.getSize(find.byKey(const ValueKey('spotlight-pages')));
      expect(pages.width, 360);
      expect(pages.height, 240);
      // the slide fills the page minus the page margin (no peeking slide)
      final card = t.getSize(find.byType(ClipRRect).first);
      expect(card.width, 360 - 2 * 16);
      expect(find.byKey(const ValueKey('spotlight-dots')), findsOneWidget);
    });

    for (final lang in ['ar', 'fr', 'en']) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('bot line fully readable: $lang x$scale', (t) async {
          _phone(t);
          await t.pumpWidget(
            _wrap(
              SpotlightCarousel(slides: const [_bot], now: _now),
              lang: lang,
              scale: scale,
            ),
          );
          expect(t.takeException(), isNull);
          final line = GamesStrings(lang).spotPlayBotLine;
          final p = t.renderObject<RenderParagraph>(find.text(line));
          expect(p.didExceedMaxLines, isFalse, reason: 'line cut');
          // scaled down a little at most, never to a tiny size
          final shown = t.getRect(find.text(line)).height;
          expect(shown / p.size.height, greaterThan(0.75));
          final head = t.renderObject<RenderParagraph>(
            find.text(GamesStrings(lang).botName(34)),
          );
          expect(head.didExceedMaxLines, isFalse);
        });
      }
    }

    testWidgets('auto-slides every 5 s', (t) async {
      _phone(t);
      await t.pumpWidget(
        _wrap(
          SpotlightCarousel(slides: const [_bot, _bot, _bot], now: _now),
          reduceMotion: false,
        ),
      );
      final page = t.widget<PageView>(find.byType(PageView));
      expect(page.controller!.page, 0);
      await t.pump(const Duration(seconds: 5));
      await t.pump(const Duration(milliseconds: 600));
      expect(page.controller!.page, 1);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a slide can carry a small second action', (t) async {
      _phone(t);
      var taps = 0;
      await t.pumpWidget(
        _wrap(
          SpotlightCarousel(
            slides: [_nbSlide(_now.add(const Duration(hours: 3)))],
            now: _now,
            extraAction: (s) => s.type == SpotType.nightBattle
                ? SpotSideButton(
                    icon: Icons.notifications_none_rounded,
                    label: 'Remind me',
                    onPressed: () => taps++,
                  )
                : null,
          ),
        ),
      );
      await t.tap(find.text('Remind me'));
      expect(taps, 1);
      expect(find.text('Open'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('Night Battle Home card (10)', () {
    testWidgets('Remind me before the game, then the set state', (t) async {
      bool? asked;
      await t.pumpWidget(
        _wrap(
          NbHomeCardView(
            game: _game(),
            now: () => _nbNow,
            onRemind: (v) => asked = v,
          ),
        ),
      );
      await t.tap(find.byKey(const ValueKey('nb-home-remind')));
      expect(asked, isTrue);
      await t.pumpWidget(
        _wrap(
          NbHomeCardView(
            game: _game(),
            now: () => _nbNow,
            reminded: true,
            onRemind: (v) => asked = v,
          ),
        ),
      );
      // compact card (9 Dec): the pill shows the time + ✓
      expect(find.text('20:20 ✓'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('nb-home-reminded')));
      expect(asked, isFalse);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('no reminder button when live or on a replay', (t) async {
      await t.pumpWidget(
        _wrap(
          Column(
            children: [
              NbHomeCardView(
                game: _game(at: _nbNow.subtract(const Duration(minutes: 1))),
                now: () => _nbNow,
                onRemind: (_) {},
              ),
              NbHomeCardView(
                replay: _game(),
                now: () => _nbNow,
                onRemind: (_) {},
              ),
            ],
          ),
        ),
      );
      expect(find.text('Remind me'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Home card turns on tonight\'s reminder (lobby path)', (
      t,
    ) async {
      // exact-alarm sheet already asked once on this phone
      SharedPreferences.setMockInitialValues({exactAskedKey: true});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            phase2FlagsProvider.overrideWithValue(
              const Phase2Flags(nightBattle: true),
            ),
            nbNowProvider.overrideWithValue(() => _nbNow),
            notifPermissionProvider.overrideWithValue(_Allowed()),
            // the 1.4.x permission path (V2 sheet: test/features/notif_v2_ui_test.dart)
            notifV2Provider.overrideWithValue(false),
            nbTonightProvider.overrideWith(
              (ref) async => NbTonight(
                status: NbStatus.game,
                game: _game(),
                day: '2026-12-13',
              ),
            ),
          ],
          child: _wrap(const NbHomeCard()),
        ),
      );
      await t.pump();
      await t.tap(find.text('Remind me'));
      // the permission check (16 Dec) adds a few awaits before the save
      for (var i = 0; i < 6; i++) {
        await t.pump();
      }
      expect(prefs.getStringList(nbRemindTonightKey), ['2026-12-13']);
      // compact card (9 Dec): the pill shows the time + ✓
      expect(find.text('20:20 ✓'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    test('reminder time = 10 min before the game, Algiers clock', () {
      expect(nbReminderTime(_game()), '20:20');
      expect(nbReminderTime(null), '20:20');
    });
  });

  group('Daily 5 reminder from Home (11)', () {
    testWidgets('shows the time, or "set a time"; opens the choice', (t) async {
      var taps = 0;
      await t.pumpWidget(
        _wrap(
          Column(
            children: [
              Daily5Card(
                state: Daily5State.ready,
                reminderTime: '18:30',
                onReminder: () => taps++,
              ),
              Daily5Card(state: Daily5State.done, onReminder: () => taps++),
              const Daily5Card(state: Daily5State.inProgress, done: 2),
            ],
          ),
        ),
      );
      expect(find.text('Reminder: 18:30'), findsOneWidget);
      expect(find.text('Set a reminder time'), findsOneWidget);
      expect(find.byKey(const ValueKey('daily5-reminder')), findsNWidgets(2));
      await t.tap(find.text('Reminder: 18:30'));
      await t.tap(find.text('Set a reminder time'));
      expect(taps, 2);
    });

    testWidgets('the same slot choice, current time pre-selected', (t) async {
      String? chosen;
      await t.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: ReminderPromptView(
              title: 'Reminder time',
              initial: slotForTime('20:30'),
              onChoose: (v) => chosen = v,
            ),
          ),
        ),
      );
      expect(find.text('Reminder time'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Remind me'));
      expect(chosen, 'after_dinner');
    });

    test('slot of a time', () {
      expect(slotForTime('18:30'), 'after_school');
      expect(slotForTime('21:30'), 'late_evening');
      expect(slotForTime('19:00'), isNull);
    });
  });

  group('Continue playing (9)', () {
    testWidgets('one slim row', (t) async {
      _phone(t);
      var taps = 0;
      await t.pumpWidget(
        _wrap(
          Column(
            children: [
              ContinuePlayingCard(
                subject: FSubject.physics,
                worldNumber: 2,
                worldTitle:
                    'Waves and a very long chapter title that never ends',
                level: 4,
                onTap: () => taps++,
              ),
            ],
          ),
        ),
      );
      expect(t.takeException(), isNull);
      final h = t
          .getSize(find.byKey(const ValueKey('continue-playing')))
          .height;
      expect(h, inInclusiveRange(56, 64));
      expect(find.text('Continue · Level 4'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('continue-playing')));
      expect(taps, 1);
    });
  });

  group('episode cards (20)', () {
    for (final lang in ['ar', 'fr', 'en']) {
      testWidgets('front says tap to see the answer ($lang)', (t) async {
        await t.pumpWidget(
          _wrap(
            EpisodeCardsView(
              cards: const [(front: 'Q1', back: 'A1')],
              accent: Colors.green,
              onDone: () {},
            ),
            lang: lang,
          ),
        );
        expect(find.text(GamesStrings(lang).tapToFlip), findsOneWidget);
      });
    }

    testWidgets('visible flip to the answer, and back', (t) async {
      await t.pumpWidget(
        _wrap(
          EpisodeCardsView(
            cards: const [
              (front: 'Where?', back: 'Here'),
              (front: 'Two', back: 'B'),
            ],
            accent: Colors.green,
            onDone: () {},
          ),
          reduceMotion: false,
        ),
      );
      expect(find.text('Tap to see the answer'), findsOneWidget);
      await t.tap(find.text('Where?'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      // mid-flip: the card is turned (not flat)
      final mid = t.widget<Transform>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('card-front')),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(mid.transform == Matrix4.identity(), isFalse);
      await t.pumpAndSettle();
      expect(find.text('Here'), findsOneWidget);
      expect(find.text('Answer'), findsOneWidget);
      expect(find.text('Tap to flip back'), findsOneWidget);
      await t.tap(find.text('Here'));
      await t.pumpAndSettle();
      expect(find.text('Where?'), findsOneWidget);
      expect(find.text('Tap to see the answer'), findsOneWidget);
    });
  });
}
