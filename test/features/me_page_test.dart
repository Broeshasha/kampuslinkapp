import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/founder.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/catalog/catalog.dart'
    show Catalog, catalogValueProvider, isBacProvider, isUniversityProvider;
import 'package:kampuslink/data/learning/feed_repository.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:kampuslink/data/motivation/bac_readiness.dart';
import 'package:kampuslink/data/motivation/motivation_providers.dart';
import 'package:kampuslink/data/profile/live_division.dart';
import 'package:kampuslink/data/providers.dart' show pendingOpsProvider;
import 'package:kampuslink/features/profile/guest_save.dart';
import 'package:kampuslink/features/profile/language_picker.dart';
import 'package:kampuslink/features/profile/profile_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Stats extends ServerStatsController {
  @override
  AsyncValue<Map<String, dynamic>?> build() => const AsyncData({
    'username': 'blue_falcon_27',
    'speciality_name': 'Sciences expérimentales',
    'xp': 340,
    'current_streak': 4,
    // never shown on Me (minors): school / wilaya
    'university_name': 'Lycée X',
    'wilaya': 'Oran',
  });
}

Future<void> _pump(
  WidgetTester tester, {
  bool guest = false,
  Division? division,
  bool nightBattle = false,
  bool founder = false,
  int lessonsDone = 2,
  Size size = const Size(360, 800),
  double textScale = 1,
  String lang = 'en',
  bool university = false,
  Map<String, dynamic> config = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final router = GoRouter(
    initialLocation: '/profile',
    routes: [
      GoRoute(
        path: '/profile',
        builder: (_, _) => const ProfilePage(),
        routes: [
          GoRoute(path: 'settings', builder: (_, _) => const MeSettingsPage()),
          GoRoute(path: 'saved', builder: (_, _) => const Text('SAVED PAGE')),
          GoRoute(
            path: 'downloads',
            builder: (_, _) => const Text('DOWNLOADS PAGE'),
          ),
        ],
      ),
      GoRoute(path: '/nb', builder: (_, _) => const Text('NB LOBBY')),
      GoRoute(path: '/doctor', builder: (_, _) => const Text('DOCTOR')),
      GoRoute(path: '/modules', builder: (_, _) => const Text('STUDY')),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(), // a fresh app each time (new overrides)
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        isGuestProvider.overrideWithValue(guest),
        catalogValueProvider.overrideWithValue(Catalog(config: config)),
        isBacProvider.overrideWithValue(!university),
        isUniversityProvider.overrideWithValue(university),
        founderToolsProvider.overrideWithValue(founder),
        phase2FlagsProvider.overrideWithValue(
          Phase2Flags(nightBattle: nightBattle, newLook: true, homeV2: true),
        ),
        serverStatsProvider.overrideWith(_Stats.new),
        studyDaysProvider.overrideWith(
          (ref) => Stream.value(const {'2026-12-04': 1500}),
        ),
        lessonsDoneProvider.overrideWith((ref) => Stream.value(lessonsDone)),
        savedCardsProvider.overrideWith(
          (ref) => Stream.value(const <FeedCard>[]),
        ),
        pendingOpsProvider.overrideWith((ref) => Stream.value(0)),
        missionProvider.overrideWith((ref) async => null),
        bacCountdownProvider.overrideWithValue((value: 26, days: false)),
        bacReadinessProvider.overrideWith(
          (ref) async => const [
            SubjectReadiness(
              BacSubject(key: 'math', modules: [1], coef: 5),
              0.4,
            ),
          ],
        ),
        liveDivisionProvider.overrideWith((ref) async => division),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp.router(
          theme: AppTheme.dark,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('me-settings-icon')));
  await tester.pumpAndSettle();
  expect(find.byType(MeSettingsPage), findsOneWidget);
}

Future<void> _see(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  expect(f, findsWidgets);
}

void main() {
  testWidgets('Me: avatar, @username, streak, this week, bac journey; '
      'no Shop, no school, no wilaya', (tester) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('me-avatar')), findsOneWidget);
    expect(find.text('@blue_falcon_27'), findsOneWidget);
    expect(find.byKey(const ValueKey('me-streak')), findsOneWidget);
    expect(find.text('4'), findsWidgets);
    await _see(tester, find.text('340')); // XP
    await _see(tester, find.text('25')); // minutes (1500 s)
    await _see(tester, find.byKey(const ValueKey('me-bac-journey')));
    expect(find.text('About 26 weeks to the bac'), findsOneWidget);
    expect(find.textContaining('Shop'), findsNothing);
    expect(find.textContaining('Store'), findsNothing);
    expect(find.textContaining('Lycée'), findsNothing);
    expect(find.textContaining('Oran'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('division: never a fake one', (tester) async {
    // no league row, Night Battle off -> nothing at all
    await _pump(tester);
    expect(find.byKey(const ValueKey('me-division-none')), findsNothing);
    expect(find.text('Bronze'), findsNothing);
    // no league row, Night Battle on -> the invitation, tap = lobby
    await _pump(tester, nightBattle: true);
    expect(find.text('Play a Night Battle to get your division'), findsOne);
    expect(find.text('Bronze'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('me-division-none')));
    await tester.pumpAndSettle();
    expect(find.text('NB LOBBY'), findsOneWidget);
    // a real row -> its name
    await _pump(tester, division: Division.legend, nightBattle: true);
    expect(find.text('Bac Legend'), findsOneWidget);
  });

  test('division names: only the 5 real ones; unknown = none', () {
    expect(divisionFrom('gold'), Division.gold);
    expect(divisionFrom('platinum'), Division.gold);
    expect(divisionFrom('legend'), Division.legend);
    expect(divisionFrom(null), isNull);
    expect(divisionFrom(''), isNull);
    expect(divisionFrom('master'), isNull);
  });

  testWidgets('guest card: guests with progress only, button fits at 320', (
    tester,
  ) async {
    await _pump(tester, guest: false);
    expect(find.byType(GuestSaveCard), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-save-card')), findsNothing);
    await _pump(
      tester,
      guest: true,
      size: const Size(320, 640),
      textScale: 1.3,
      lang: 'ar',
    );
    expect(find.byKey(const ValueKey('guest-save-card')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // no progress yet -> no card (never at first launch)
  });

  testWidgets('nothing cut at 320 wide, text x1.3, Arabic and French', (
    tester,
  ) async {
    for (final lang in ['ar', 'fr']) {
      await _pump(
        tester,
        size: const Size(320, 640),
        textScale: 1.3,
        lang: lang,
        nightBattle: true,
        division: Division.diamond,
      );
      await _see(tester, find.byKey(const ValueKey('me-settings')));
      expect(tester.takeException(), isNull);
      // the «Settings» row at the end of Me opens the same page
      await tester.tap(find.byKey(const ValueKey('me-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(MeSettingsPage), findsOneWidget);
      await _see(tester, find.byKey(const ValueKey('me-delete')));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('every old Profile function is reachable from Me', (
    tester,
  ) async {
    await _pump(tester, founder: true);
    // library on Me itself
    await _see(tester, find.byKey(const ValueKey('me-saved')));
    await tester.tap(find.byKey(const ValueKey('me-saved')));
    await tester.pumpAndSettle();
    expect(find.text('SAVED PAGE'), findsOneWidget);
    await _pump(tester, founder: true);
    await _see(tester, find.byKey(const ValueKey('me-downloads')));
    await tester.tap(find.byKey(const ValueKey('me-downloads')));
    await tester.pumpAndSettle();
    expect(find.text('DOWNLOADS PAGE'), findsOneWidget);
    // settings
    await _pump(tester, founder: true);
    await _openSettings(tester);
    expect(find.text('My studies'), findsOneWidget);
    await _see(tester, find.byType(LanguagePicker));
    await _see(tester, find.text('Dark'));
    await _see(tester, find.text('Text size'));
    await _see(tester, find.text('Game sounds'));
    await _see(tester, find.byKey(const ValueKey('me-show-everything')));
    await _see(tester, find.text('Send feedback'));
    await _see(tester, find.text('Telegram'));
    await _see(tester, find.textContaining('Version'));
    await _see(tester, find.byKey(const ValueKey('me-doctor')));
    await _see(tester, find.byKey(const ValueKey('me-sign-out')));
    await _see(tester, find.byKey(const ValueKey('me-delete')));
    expect(find.textContaining('Shop'), findsNothing);
  });

  const frozenNote =
      'Fhemt is now focused on the bac. '
      'Your university content stays available here.';

  testWidgets('university = frozen: My studies is read-only with the note', (
    tester,
  ) async {
    await _pump(tester, university: true);
    await _openSettings(tester);
    final tile = find.byKey(const ValueKey('university-studies'));
    expect(tile, findsOneWidget);
    expect(find.textContaining(frozenNote), findsOneWidget);
    // their own studies stay visible
    expect(find.textContaining('Sciences expérimentales'), findsWidgets);
    // read-only: no speciality change, a tap goes nowhere
    expect(
      find.descendant(
        of: tile,
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsNothing,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(MeSettingsPage), findsOneWidget);
  });

  testWidgets('a bac student sees no university item in Settings', (
    tester,
  ) async {
    await _pump(tester);
    await _openSettings(tester);
    expect(find.byKey(const ValueKey('university-studies')), findsNothing);
    expect(find.textContaining(frozenNote), findsNothing);
    expect(find.text('My year & semester'), findsNothing);
    expect(find.textContaining('niversit'), findsNothing);
  });

  testWidgets('source of the Quran text: from the server, no line when missing or wrong', (tester) async {
    const good = {
      'ar': 'مصدر النص القرآني: مشروع تنزيل، tanzil.net',
      'fr': 'Source du texte coranique : Tanzil Project, tanzil.net',
      'en': 'Quran text source: Tanzil Project, tanzil.net',
      'url': 'https://tanzil.net',
    };
    final line = find.byKey(const ValueKey('quran-source'));
    for (final lang in ['ar', 'fr', 'en']) {
      await _pump(tester, lang: lang, config: {'quran_source': good});
      await _openSettings(tester);
      await _see(tester, line);
      expect(find.descendant(of: line, matching: find.text(good[lang]!)), findsOneWidget);
      expect(tester.widget<ListTile>(find.descendant(of: line, matching: find.byType(ListTile))).onTap, isNotNull);
    }
    for (final wrong in <Object?>[
      null,
      true,
      'Tanzil',
      {...good, 'url': 'http://tanzil.net'},
      {...good, 'url': 'javascript:alert(1)'},
      {...good, 'url': null},
      {...good, 'ar': ''},
      {...good, 'fr': 3},
      {'en': 'x', 'url': 'https://tanzil.net'},
    ]) {
      await _pump(tester, config: {'quran_source': ?wrong});
      await _openSettings(tester);
      await _see(tester, find.byIcon(Icons.privacy_tip_outlined));
      expect(line, findsNothing, reason: '$wrong');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('avatar: pick one, it stays (this phone)', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('me-avatar')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('3'));
    await tester.tap(find.byKey(const ValueKey('me-avatar-save')));
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(
      tester.element(find.byType(ProfilePage)),
    );
    expect(c.read(meAvatarProvider), 2);
  });

  testWidgets('settings: light mode for older phones (Auto / On / Off)', (
    tester,
  ) async {
    await _pump(tester);
    await _openSettings(tester);
    await _see(tester, find.text('Light mode for older phones'));
    final c = ProviderScope.containerOf(
      tester.element(find.byType(MeSettingsPage)),
    );
    expect(c.read(liteChoiceProvider), LiteChoice.auto);
    await _see(tester, find.byKey(const ValueKey('me-lite-on')));
    await tester.tap(find.byKey(const ValueKey('me-lite-on')));
    await tester.pumpAndSettle();
    expect(c.read(liteChoiceProvider), LiteChoice.on);
    await tester.tap(find.byKey(const ValueKey('me-lite-off')));
    await tester.pumpAndSettle();
    expect(c.read(liteChoiceProvider), LiteChoice.off);
  });
}
