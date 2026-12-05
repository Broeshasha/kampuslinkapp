import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/app_shell.dart';
import 'package:kampuslink/app/router.dart';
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
    'the shell has 4 tabs: Home / Study / Reels / Me (Phase 2 pill)',
    (tester) async {
      _phone(tester);
    await pumpApp(tester);
      expect(find.byType(FhemtNavBar), findsOneWidget);
      expect(fhemtTabs(const FhemtStrings('en')).map((t) => t.label), [
        'Home',
        'Study',
        'Reels',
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
      await tester.tap(find.byIcon(Icons.video_library_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(ReelsPage), findsOneWidget);
      expect(
        _router(tester).routerDelegate.currentConfiguration.uri.path,
        '/reels',
      );
      await tester.tap(find.byIcon(Icons.account_circle_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
    },
  );

  testWidgets('Reels never shows an empty screen (no videos, nothing stored)', (
    tester,
  ) async {
    _phone(tester);
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.video_library_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsEmpty), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget); // Go to Study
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
