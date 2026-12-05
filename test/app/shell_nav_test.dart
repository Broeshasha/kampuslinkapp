import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/app_shell.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/features/home/home_page.dart';
import 'package:kampuslink/features/profile/profile_page.dart';
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';

import '../helpers/pump_app.dart';

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(routerProvider);

void main() {
  testWidgets(
    'the shell has 4 tabs: Home / Study / Reels / Me (Phase 2 pill)',
    (tester) async {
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
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.video_library_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ReelsEmpty), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget); // Go to Study
  });

  testWidgets('nav bar hidden inside a module (full screen, back arrow)', (
    tester,
  ) async {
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
    await pumpApp(tester);
    _router(tester).go('/modules/3001/lesson/5');
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FhemtNavBar), findsNothing);
    _router(tester).go('/modules/3001/lesson/5/quiz');
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FhemtNavBar), findsNothing);
    _router(tester).go('/home');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('nav bar hidden on a game level / map pushed by code', (
    tester,
  ) async {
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
    Navigator.of(tester.element(find.byType(HomePage))).push(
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

  test('a tab counts its pages; popups do not count', () {
    final o = TabDepthObserver();
    final page = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final page2 = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final sheet = RawDialogRoute<void>(
      pageBuilder: (_, _, _) => const SizedBox(),
    );
    o.didPush(page, null);
    expect(o.depth.value, 1);
    o.didPush(sheet, page);
    expect(o.depth.value, 1);
    o.didPush(page2, page);
    expect(o.depth.value, 2);
    o.didPop(page2, page);
    expect(o.depth.value, 1);
  });
}
