import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/app_shell.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/data/resume/resume_store.dart';
import 'package:kampuslink/features/notif_v2/notif_settings_page.dart';
import 'package:kampuslink/features/play/play_page.dart';
import 'package:kampuslink/features/profile/profile_page.dart';
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';

import '../helpers/pump_app.dart';

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(routerProvider);

/// A phone (the default 800 dp test view gets the tablet rail).
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'the shell has 4 tabs: Home / Study / Reels / Play (Nav V2, no Me tab)',
    (tester) async {
      _phone(tester);
      await pumpApp(tester);
      expect(find.byType(FhemtNavBar), findsOneWidget);
      expect(fhemtTabs(const FhemtStrings('en')).map((t) => t.label), [
        'Home',
        'Study',
        'Reels',
        'Play',
      ]);
      // the 4 tab buttons (Semantics hint "i/4")
      for (var i = 1; i <= 4; i++) {
        expect(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.hint == '$i/4',
          ),
          findsOneWidget,
        );
      }
      // no Me tab any more: the profile is the avatar
      expect(find.byIcon(Icons.account_circle_outlined), findsNothing);
      await tester.tap(find.byIcon(Icons.sports_esports_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(PlayPage), findsOneWidget);
      expect(
        _router(tester).routerDelegate.currentConfiguration.uri.path,
        '/play',
      );
      // the active Play item is the amber pill
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              (w.decoration as BoxDecoration?)?.color == playAmber,
        ),
        findsOneWidget,
      );
      // the Reels tab: today's cards inside the shell, nav bar kept,
      // no close button
      await tester.tap(find.byIcon(Icons.video_library_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(ReelsPage), findsOneWidget);
      expect(tester.widget<ReelsPage>(find.byType(ReelsPage)).asTab, isTrue);
      expect(find.byType(FhemtNavBar), findsOneWidget);
      expect(find.byKey(const ValueKey('reels-close')), findsNothing);
      expect(
        _router(tester).routerDelegate.currentConfiguration.uri.path,
        '/reels-tab',
      );
    },
  );

  testWidgets('the avatar opens the profile; Back returns to the tab', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    for (final tab in [Icons.home_outlined, Icons.sports_esports_outlined]) {
      if (find.byIcon(tab).evaluate().isNotEmpty) {
        await tester.tap(find.byIcon(tab));
        await tester.pumpAndSettle();
      }
      final avatar = find.byKey(const ValueKey('profile-avatar'));
      expect(avatar, findsOneWidget);
      await tester.tap(avatar);
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
      // above the tabs: no nav bar, a back arrow
      expect(find.byType(FhemtNavBar), findsNothing);
      await tester.tap(find.byKey(const ValueKey('me-back')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.byType(FhemtNavBar), findsOneWidget);
    }
    // the Study tab has it too
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-avatar')), findsOneWidget);
    // system Back from the profile also returns to the tab
    await tester.tap(find.byKey(const ValueKey('profile-avatar')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    expect(
      _router(tester).routerDelegate.currentConfiguration.uri.path,
      '/modules',
    );
  });

  testWidgets('Android Back on the Study / Reels / Play roots goes Home first '
      '(polish 2); inside a tab it pops the page', (tester) async {
    _phone(tester);
    await pumpApp(tester);
    String path() => _router(tester).routerDelegate.currentConfiguration.uri.path;
    for (final tab in [
      Icons.menu_book_outlined,
      Icons.video_library_outlined,
      Icons.sports_esports_outlined,
    ]) {
      await tester.tap(find.byIcon(tab));
      await tester.pumpAndSettle();
      expect(path(), isNot('/home'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(path(), '/home', reason: 'Back from $tab');
      expect(find.byType(FhemtNavBar), findsOneWidget);
    }
    // a page inside a tab: Back pops that page, not the tab
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-avatar')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(path(), '/modules');
  });

  testWidgets('old Me links still work (/me, /profile, push targets)', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    final r = _router(tester);
    // a notification tap pushes its route: settings above Home, Back = Home
    unawaited(r.push('/profile/notifications'));
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsNothing);
    expect(find.byType(NotifSettingsPage), findsOneWidget);
    r.pop();
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsOneWidget);
    // the old /me short link and a cold-start /profile
    r.go('/me');
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(r.routerDelegate.currentConfiguration.uri.path, '/profile');
    // nothing below it: Back lands on Home, never outside the app
    await tester.tap(find.byKey(const ValueKey('me-back')));
    await tester.pumpAndSettle();
    expect(r.routerDelegate.currentConfiguration.uri.path, '/home');
    expect(find.byType(FhemtNavBar), findsOneWidget);
    // settings from the profile: pushed, Back = the profile
    r.go('/profile');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('me-settings-icon')));
    await tester.pumpAndSettle();
    expect(find.byType(MeSettingsPage), findsOneWidget);
    r.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    // university "studies" still lands on settings
    r.go('/profile/studies');
    await tester.pumpAndSettle();
    expect(r.routerDelegate.currentConfiguration.uri.path, '/profile/settings');
    expect(find.byType(MeSettingsPage), findsOneWidget);
  });

  testWidgets('laptop: the rail has the same 4 tabs and the avatar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpApp(tester);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.destinations.length, 4);
    expect(find.byType(FhemtNavBar), findsNothing);
    final avatar = find.byKey(const ValueKey('profile-avatar'));
    expect(avatar, findsOneWidget);
    // top end of the screen
    expect(tester.getCenter(avatar).dy, lessThan(100));
    await tester.tap(avatar);
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('me-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.video_library_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsPage), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  testWidgets('Reels is a full-screen page (/reels), never an empty screen', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    unawaited(_router(tester).push('/reels'));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsPage), findsOneWidget);
    expect(find.byType(FhemtNavBar), findsNothing);
    expect(find.byType(ReelsEmpty), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget); // Go to Study
    // the way out
    await tester.tap(find.byKey(const ValueKey('reels-close')));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsPage), findsNothing);
    expect(find.byType(FhemtNavBar), findsOneWidget);
    // one subject / chapter deck from a route
    unawaited(_router(tester).push('/reels?module=3001&lessons=5,6&start=2'));
    await tester.pumpAndSettle();
    final page = tester.widget<ReelsPage>(find.byType(ReelsPage));
    expect(page.scope?.moduleId, 3001);
    expect(page.scope?.lessons, [5, 6]);
    expect(page.start, 2);
  });

  testWidgets('the server tab list is followed (rollback to a Reels tab)', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(FhemtNavBar)),
    );
    expect(c.read(shellTabsProvider), defaultShellTabs);
    final bar = tester.widget<FhemtNavBar>(find.byType(FhemtNavBar));
    expect(bar.tabs, defaultShellTabs);
    expect(bar.selectedIndex, 0);
  });

  testWidgets('resume bar above the nav on a tab root, not on full screens', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    expect(find.byKey(const ValueKey('resume-bar')), findsNothing);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(FhemtNavBar)),
    );
    await c
        .read(resumeProvider.notifier)
        .started(
          ResumeItem(kind: ResumeKind.cards, moduleId: 0, at: DateTime.now()),
        );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('resume-bar')), findsOneWidget);
    // above the pill
    expect(
      tester.getCenter(find.byKey(const ValueKey('resume-bar'))).dy,
      lessThan(tester.getTopLeft(find.byType(FhemtNavBar)).dy),
    );
    await tester.tap(find.byIcon(Icons.sports_esports_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('resume-bar')), findsOneWidget);
    // tap = resume: today's cards, full screen, no bar
    await tester.tap(find.byKey(const ValueKey('resume-bar')));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsPage), findsOneWidget);
    expect(find.byKey(const ValueKey('resume-bar')), findsNothing);
  });

  testWidgets('nav bar hidden inside a module (full screen, back arrow)', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    _router(tester).go('/modules/3001');
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsNothing);
    expect(find.byType(BackButton), findsWidgets);
    _router(tester).go('/modules');
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsOneWidget);
  });

  testWidgets('nav bar hidden on lesson and quiz routes', (tester) async {
    _phone(tester);
    await pumpApp(tester);
    _router(tester).go('/modules/3001/lesson/5');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(FhemtNavBar), findsNothing);
    _router(tester).go('/modules/3001/lesson/5/quiz');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(FhemtNavBar), findsNothing);
    _router(tester).go('/home');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('nav bar hidden on a game level / map pushed by code', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    // the level game: pushed on the root navigator (startLevel)
    final rootNav = Navigator.of(
      tester.element(find.byType(FhemtNavBar)),
      rootNavigator: true,
    );
    rootNav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('level')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('level'), findsOneWidget);
    expect(find.byType(FhemtNavBar), findsNothing);
    rootNav.pop();
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsOneWidget);
    // a map pushed on the Home tab's own navigator (GamesMapPage)
    tester
        .state<NavigatorState>(
          find
              .descendant(
                of: find.byType(AppShell),
                matching: find.byType(Navigator),
              )
              .first,
        )
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('map')),
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('map'), findsOneWidget);
    expect(find.byType(FhemtNavBar), findsNothing);
    Navigator.of(tester.element(find.text('map'))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(FhemtNavBar), findsOneWidget);
  });

  testWidgets('a tab counts its pages; popups do not count', (tester) async {
    final o = TabDepthObserver();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [o],
        home: const Text('root'),
      ),
    );
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const Text('popup'),
    );
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
    nav.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('page')),
    );
    await tester.pumpAndSettle();
    expect(o.depth.value, 2);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(o.depth.value, 1);
  });
}
