// Eagle Eye pictures with DEMO data (docs/claude/GOD_MODE_REPORT.md):
//   flutter test --no-pub -j 1 test_screens/god_shots_test.dart --update-goldens
// writes docs/claude/screens_god/<section>.png (phone 412 wide + laptop 1366 wide).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/features/god/god_journey_page.dart';
import 'package:kampuslink/features/god/god_mode_page.dart';
import 'package:kampuslink/features/god/god_switch_sheet.dart';

import '../test/god/god_fixture.dart';
import 'app_harness.dart' show loadShotFonts;
import 'shot_env.dart';

const _out = 'C:/kampuslink/docs/claude/screens_god';

Future<void> _shot(WidgetTester t, String name, Widget child, Size size, {Future<void> Function()? then}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final o = await godOverrides(FakeGod());
  await t.pumpWidget(ProviderScope(
    overrides: o,
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: shotAppTheme(), home: child),
  ));
  await t.pumpAndSettle();
  await then?.call();
  await t.pumpAndSettle();
  if (autoUpdateGoldenFiles) {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('${shotDir(_out)}/${shotName(name)}.png'));
  }
}

void main() {
  setUpAll(loadShotFonts);
  const phone = Size(412, 4200), laptop = Size(1366, 3200);

  // the whole page, long (every section in one picture)
  testWidgets('phone_all', (t) => _shot(t, 'phone_all', const GodModePage(), phone));
  testWidgets('laptop_all', (t) => _shot(t, 'laptop_all', const GodModePage(), laptop));
  // one picture per section (phone)
  for (final k in ['growth', 'learning', 'content', 'notif', 'features', 'system', 'switches']) {
    testWidgets('phone_$k', (t) => _shot(t, 'phone_$k', const GodModePage(), const Size(412, 900), then: () async {
      await t.scrollUntilVisible(find.byKey(Key('god-card-$k')), 300, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
    }));
  }
  testWidgets('phone_switch_sheet', (t) => _shot(
    t,
    'phone_switch_sheet',
    Scaffold(body: GodSwitchSheet(def: (demoSwitches()['switches'] as List)[5] as Map<String, dynamic>)),
    const Size(412, 900),
    then: () async {
      await t.tap(find.byKey(const Key('god-value-off')));
      await t.pump();
      await t.enterText(find.byKey(const Key('god-yes')), 'YES');
    },
  ));
  testWidgets('phone_journey', (t) => _shot(t, 'phone_journey', const GodJourneyPage(), const Size(412, 1900)));
}
