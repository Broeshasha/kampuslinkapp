import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/god/god_api.dart';
import 'package:kampuslink/data/god/god_values.dart' show CdnFacts;
import 'package:kampuslink/features/god/god_journey_page.dart';
import 'package:kampuslink/features/god/god_mode_page.dart';
import 'package:kampuslink/features/god/god_switch_sheet.dart';

import 'god_fixture.dart';

Future<void> _pump(WidgetTester t, List<Override> o, Widget child) async {
  t.view.physicalSize = const Size(1200, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(overrides: o, child: MaterialApp(theme: AppTheme.light, home: child)));
  await t.pumpAndSettle();
}

/// The page's own vertical list (cards hold small horizontal tables too).
final _main = find.byType(Scrollable).first;

void main() {
  journeyTests();
  testWidgets('a student sees nothing, and no call is made', (t) async {
    final fake = FakeGod();
    await _pump(t, await godOverrides(fake, admin: false), const GodModePage());
    expect(find.byKey(const Key('god-not-available')), findsOneWidget);
    expect(fake.calls, isEmpty);
  });

  testWidgets('the admin: 5 tiles, "<10" shown as is, every card', (t) async {
    final fake = FakeGod(answers: {
      'god_today': {...demoToday(), 'new_today': {'now': '<10', 'before': 12, 'trend': null}},
      'god_days': demoDays(),
      'god_system': demoSystem(),
      'god_switches': demoSwitches(),
    });
    await _pump(t, await godOverrides(fake), const GodModePage());
    expect(find.text('Eagle Eye'), findsOneWidget); // the new name (22 Dec), not "God mode"
    expect(find.text('God mode'), findsNothing);
    for (final k in ['new', 'active', 'week', 'd7', 'status']) {
      expect(find.byKey(Key('god-tile-$k')), findsOneWidget, reason: k);
    }
    expect(find.descendant(of: find.byKey(const Key('god-tile-new')), matching: find.text('<10')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('god-tile-status')), matching: find.text('GREEN')), findsOneWidget);
    for (final k in ['growth', 'learning', 'content', 'notif', 'features']) {
      await t.scrollUntilVisible(find.byKey(Key('god-card-$k')), 300, scrollable: _main);
      expect(find.byKey(Key('god-card-$k')), findsOneWidget, reason: k);
    }
    await t.scrollUntilVisible(find.byKey(const Key('god-switch-notif_v2_mode')), 300, scrollable: _main);
    expect(find.byKey(const Key('god-switch-videos')), findsOneWidget);
    // students' ids never reach the app: the fixture has none, and no call asks for any
    expect(fake.calls.map((c) => c['name']).toSet(), {'god_today', 'god_days', 'god_system', 'god_switches'});
  });

  testWidgets('one slow source never blocks the rest (each card has Try again)', (t) async {
    final fake = FakeGod(answers: {
      'god_today': demoToday(),
      'god_days': Exception('timeout'),
      'god_system': demoSystem(),
      'god_switches': demoSwitches(),
    });
    await _pump(t, await godOverrides(fake), const GodModePage());
    expect(find.text('212'), findsOneWidget); // tiles fine
    expect(find.byKey(const Key('god-retry')), findsWidgets); // the day cards offer Try again
    fake.answers['god_days'] = demoDays();
    await t.tap(find.byKey(const Key('god-retry')).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('god-retry')), findsNothing);
  });

  testWidgets('offline: the last saved numbers with their date', (t) async {
    final o = await godOverrides(FakeGod());
    // first visit online saves the copies
    await _pump(t, o, const GodModePage());
    final offline = FakeGod(answers: {
      'god_today': Exception('offline'),
      'god_days': Exception('offline'),
      'god_system': Exception('offline'),
      'god_switches': Exception('offline'),
    });
    await t.pumpWidget(const SizedBox());
    final p = o.first; // same prefs
    await _pump(t, [
      p,
      ...o.skip(1).take(1),
      godApiProvider.overrideWithValue(GodApi(offline.rpc)),
      godCdnProvider.overrideWith((ref) async => const CdnFacts(readOk: false)),
    ], const GodModePage());
    expect(find.text('212'), findsOneWidget); // tiles: the 5-minute copy
    await t.scrollUntilVisible(find.byKey(const Key('god-stale')).first, 300, scrollable: _main);
    expect(find.byKey(const Key('god-stale')), findsWidgets);
  });

  group('switch sheet', () {
    Future<FakeGod> open(WidgetTester t, Map<String, dynamic> def) async {
      final fake = FakeGod();
      await _pump(t, await godOverrides(fake), Scaffold(body: GodSwitchSheet(def: def)));
      return fake;
    }

    final brain = demoSwitches()['switches'][1] as Map<String, dynamic>;
    final ranker = demoSwitches()['switches'][2] as Map<String, dynamic>;

    testWidgets('dangerous: Change stays off until YES is typed; the call carries YES', (t) async {
      final fake = await open(t, brain);
      Finder change() => find.byKey(const Key('god-sheet-change'));
      bool enabled() => t.widget<FilledButton>(change()).onPressed != null;
      expect(enabled(), isFalse);
      await t.tap(find.byKey(const Key('god-value-on')));
      await t.pump();
      expect(find.byKey(const Key('god-sheet-happens')), findsOneWidget);
      expect(find.byKey(const Key('god-sheet-back')), findsOneWidget);
      expect(enabled(), isFalse);
      await t.enterText(find.byKey(const Key('god-yes')), 'yes');
      await t.pump();
      expect(enabled(), isFalse);
      await t.enterText(find.byKey(const Key('god-yes')), 'YES');
      await t.pump();
      expect(enabled(), isTrue);
      await t.tap(change());
      await t.pumpAndSettle();
      expect(fake.calls.last, {'name': 'god_set_switch', 'p_key': 'brain_mode', 'p_value': 'on', 'p_confirm': 'YES'});
    });

    testWidgets('normal switch: no YES field; the current value cannot be picked', (t) async {
      final fake = await open(t, ranker);
      expect(find.byKey(const Key('god-yes')), findsNothing);
      await t.tap(find.byKey(const Key('god-value-off'))); // = current: disabled
      await t.pump();
      expect(t.widget<FilledButton>(find.byKey(const Key('god-sheet-change'))).onPressed, isNull);
      await t.tap(find.byKey(const Key('god-value-on')));
      await t.pump();
      await t.tap(find.byKey(const Key('god-sheet-change')));
      await t.pumpAndSettle();
      expect(fake.calls.last['p_confirm'], isNull);
    });

    testWidgets('notif_planner: "shadow" (production) is shown as now, is the way back, the other two can be picked', (t) async {
      final planner = demoSwitches()['switches'][3] as Map<String, dynamic>;
      final fake = await open(t, planner);
      expect(find.text('Push times planner · now: shadow'), findsOneWidget);
      expect(find.byKey(const Key('god-yes')), findsNothing);
      for (final v in ['rules_v1', 'shadow', 'brain_v1']) {
        expect(find.byKey(Key('god-value-$v')), findsOneWidget, reason: v);
      }
      await t.tap(find.byKey(const Key('god-value-shadow'))); // = current: disabled
      await t.pump();
      expect(t.widget<FilledButton>(find.byKey(const Key('god-sheet-change'))).onPressed, isNull);
      await t.tap(find.byKey(const Key('god-value-rules_v1')));
      await t.pump();
      expect(find.textContaining('Set it back to "shadow"'), findsOneWidget);
      await t.tap(find.byKey(const Key('god-sheet-change')));
      await t.pumpAndSettle();
      expect(fake.calls.last, {'name': 'god_set_switch', 'p_key': 'notif_planner', 'p_value': 'rules_v1', 'p_confirm': null});
    });

    testWidgets('the server refuses: the reason is shown, nothing else happens', (t) async {
      final fake = FakeGod(answers: {'god_set_switch': {'ok': false, 'error': 'type_yes'}});
      await _pump(t, await godOverrides(fake), Scaffold(body: GodSwitchSheet(def: ranker)));
      await t.tap(find.byKey(const Key('god-value-on')));
      await t.pump();
      await t.tap(find.byKey(const Key('god-sheet-change')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('god-sheet-error')), findsOneWidget);
    });
  });
}


void journeyTests() {
  testWidgets('journey: ticks, "<10" as is, the key is never shown back', (t) async {
    final fake = FakeGod(answers: {'god_journey_admin': demoJourney()});
    await _pump(t, await godOverrides(fake), const GodJourneyPage());
    expect(find.text('last week: <10'), findsOneWidget);
    expect(find.text('last week: 184'), findsOneWidget);
    expect(find.text('100 students a week'), findsOneWidget);
    expect(find.textContaining('chose "Monday"'), findsOneWidget);
    await t.tap(find.byKey(const Key('gj-tick-weekly_active')));
    await t.pumpAndSettle();
    expect(fake.calls.where((c) => c['name'] == 'god_journey_set').single, {'name': 'god_journey_set', 'p_what': 'tick:weekly_active', 'p_value': true});
    expect(fake.calls.last['name'], 'god_journey_admin'); // reloaded after the save
    // a short key is refused here, before any call
    await t.enterText(find.byKey(const Key('gj-key')), 'short');
    await t.tap(find.text('Save').first);
    await t.pumpAndSettle();
    expect(find.text('The key needs 24 or more characters.'), findsOneWidget);
    expect(fake.calls.where((c) => c['p_what'] == 'key'), isEmpty);
    final key = 'k' * 30;
    await t.enterText(find.byKey(const Key('gj-key')), key);
    await t.tap(find.text('Save').first);
    await t.pumpAndSettle();
    expect(fake.calls.where((c) => c['p_what'] == 'key').single['p_value'], key);
    expect(find.text(key), findsNothing); // the field is cleared
  });
}
