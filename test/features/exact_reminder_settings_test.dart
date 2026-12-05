import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/push/push_registration.dart';
import 'package:kampuslink/data/reminders/exact_reminders.dart';
import 'package:kampuslink/data/reminders/nb_alarms.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/reminders/exact_reminder_settings.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Alarms implements NbAlarms {
  _Alarms(this.exact);
  final bool? exact;

  @override
  Future<bool?> exactAllowed() async => exact;

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<bool> isShowing(int id) async => false;

  @override
  Future<void> schedule(
    int id,
    DateTime at,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async {}

  @override
  Future<void> showNow(
    int id,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async {}
}

/// Records the calls; no plugin, no network.
class _Exact extends ExactRemindersController {
  int changes = 0;

  @override
  Future<void> changed() async => changes++;
}

Future<(SharedPreferences, _Exact, List<int>)> _pump(
  WidgetTester tester, {
  required Phase2Flags flags,
  bool? exact = true,
  String lang = 'en',
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final exactCtl = _Exact();
  final syncs = <int>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        phase2FlagsProvider.overrideWithValue(flags),
        nbAlarmsProvider.overrideWithValue(_Alarms(exact)),
        exactRemindersProvider.overrideWith(() => exactCtl),
        pushTokenSyncProvider.overrideWithValue(() async => syncs.add(1)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: ExactReminderSettings()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (prefs, exactCtl, syncs);
}

void main() {
  testWidgets('both switches off: nothing is shown', (tester) async {
    await _pump(tester, flags: const Phase2Flags());
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('Night Battle switch on/off saves the choice and re-plans', (
    tester,
  ) async {
    final (prefs, exactCtl, _) = await _pump(
      tester,
      flags: const Phase2Flags(nightBattle: true),
    );
    expect(find.text('Night Battle reminder'), findsOneWidget);
    expect(find.text('Messages from Fhemt'), findsNothing);
    await tester.tap(find.byKey(const Key('nb_reminder_switch')));
    await tester.pumpAndSettle();
    expect(prefs.getBool(nbRemindEveryNightKey), isTrue);
    expect(exactCtl.changes, 1);
    await tester.tap(find.byKey(const Key('nb_reminder_switch')));
    await tester.pumpAndSettle();
    expect(prefs.getBool(nbRemindEveryNightKey), isFalse);
    expect(exactCtl.changes, 2);
  });

  testWidgets('server messages switch: off is saved, the token sync runs', (
    tester,
  ) async {
    final (prefs, _, syncs) = await _pump(
      tester,
      flags: const Phase2Flags(exactReminders: true),
    );
    expect(find.text('Night Battle reminder'), findsNothing);
    final tile = find.byKey(const Key('server_nudges_switch'));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(prefs.getBool(serverNudgesOffKey), isTrue);
    expect(syncs, [1]);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(prefs.getBool(serverNudgesOffKey), isNull);
  });

  testWidgets('exact alarms refused: one line + a button; allowed: no line', (
    tester,
  ) async {
    await _pump(
      tester,
      flags: const Phase2Flags(exactReminders: true, nightBattle: true),
      exact: false,
    );
    expect(
      find.text('On this phone, reminders may come a few minutes late.'),
      findsOneWidget,
    );
    expect(find.text('Allow exact time'), findsOneWidget);
    expect(
      find.text('Never at night, during school hours or at Maghrib.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      flags: const Phase2Flags(exactReminders: true, nightBattle: true),
    );
    expect(find.text('Allow exact time'), findsNothing);
  });

  testWidgets('Arabic and French texts', (tester) async {
    await _pump(
      tester,
      flags: const Phase2Flags(exactReminders: true, nightBattle: true),
      lang: 'ar',
    );
    expect(find.text('تذكير سهرة المنافسة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      flags: const Phase2Flags(exactReminders: true, nightBattle: true),
      lang: 'fr',
    );
    expect(find.text('Rappel Night Battle'), findsOneWidget);
  });
}
