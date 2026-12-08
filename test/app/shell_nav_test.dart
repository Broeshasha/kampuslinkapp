import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/app_shell.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/data/resume/resume_store.dart';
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
    'the shell has 4 tabs: Home / Study / Play / Me (Home v2 brief A)',
    (tester) async {
      _phone(tester);
      await pumpApp(tester);
      expect(find.byType(FhemtNavBar), findsOneWidget);
      expect(fhemtTabs(const FhemtStrings('en')).map((t) => t.label), [
        'Home',
        'Study',
        'Play',
        'Me',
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
      // no Reels tab any more
      expect(find.byIcon(Icons.video_library_outlined), findsNothing);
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
      await tester.tap(find.byIcon(Icons.account_circle_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
    },
  );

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
          ResumeItem(
            kind: ResumeKind.cards,
            moduleId: 0,
            at: DateTime.now(),
          ),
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
