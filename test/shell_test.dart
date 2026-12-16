import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/features/modules/modules_page.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';

import 'helpers/pump_app.dart';

/// The 5 reference screens (dp) from the plan, at normal and 1.5x text.
const screens = [
  Size(320, 568),
  Size(360, 800),
  Size(412, 915),
  Size(768, 1024),
  Size(1280, 800),
];

/// Unselected icons of the 4 tabs (Nav V2: Home / Study / Reels / Play).
const tabIcons = [
  Icons.menu_book_outlined,
  Icons.sports_esports_outlined,
  Icons.video_library_outlined,
  Icons.home_outlined,
];

void main() {
  for (final size in screens) {
    for (final scale in [1.0, 1.5]) {
      final name = '${size.width.toInt()}x${size.height.toInt()} text x$scale';
      testWidgets('all 4 tabs fit without overflow at $name', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(tester);
        for (final icon in tabIcons) {
          await tester.tap(find.byIcon(icon).last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        // Nav V2: the profile from the avatar fits too
        await tester.tap(find.byKey(const ValueKey('profile-avatar')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('me-back')));
        await tester.pumpAndSettle();
        if (size.width < 600) {
          expect(find.byType(FhemtNavBar), findsOneWidget);
        } else {
          expect(find.byType(NavigationRail), findsOneWidget);
          expect(
            tester
                .widget<NavigationRail>(find.byType(NavigationRail))
                .destinations
                .length,
            4,
          );
        }
      });
    }
  }

  testWidgets('a tab stays alive when you switch away', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ModulesPage, skipOffstage: false), findsOneWidget);
  });
}
