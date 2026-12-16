import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/reminders/nb_alarms.dart';
import 'package:kampuslink/features/night_battle/nb_remind.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/reminders/notif_permission.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show notifV2Provider;

class _Perm implements NotifPermission {
  _Perm({required this.allowedNow, required this.grant});
  bool? allowedNow;
  final bool grant;
  int asked = 0;
  int settings = 0;

  @override
  Future<bool?> allowed() async => allowedNow;

  @override
  Future<bool> request() async {
    asked++;
    if (grant) allowedNow = true;
    return grant;
  }

  @override
  Future<void> openSettings() async => settings++;
}

/// NB PERMISSION (founder 6 Dec, Villaon V30): POST_NOTIFICATIONS was never
/// granted and no alarm planned, yet «Remind me» said yes silently.
void main() {
  // today (a fixed old date is cleaned after 3 days by setTonight)
  final day = DateTime.now().toIso8601String().substring(0, 10);

  Future<ProviderContainer> pump(WidgetTester t, _Perm perm) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late ProviderContainer c;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          notifPermissionProvider.overrideWithValue(perm),
          // the old (1.4.x) path; Notifications V2: test/features/notif_v2_ui_test.dart
          notifV2Provider.overrideWithValue(false),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                c = ProviderScope.containerOf(context);
                return Column(
                  children: [
                    TextButton(
                      onPressed: () => setNbRemindTonight(
                        context,
                        ref,
                        day: day,
                        on: true,
                      ),
                      child: const Text('tonight'),
                    ),
                    TextButton(
                      onPressed: () =>
                          setNbRemindEveryNight(context, ref, on: true),
                      child: const Text('every'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    return c;
  }

  testWidgets('already allowed: reminder on, no dialog', (t) async {
    final perm = _Perm(allowedNow: true, grant: true);
    final c = await pump(t, perm);
    await t.tap(find.text('tonight'));
    await t.pumpAndSettle();
    expect(c.read(nbReminderPrefsProvider).remindOn(day), isTrue);
    expect(perm.asked, 0);
  });

  testWidgets('missing: Android dialog first; allowed -> on', (t) async {
    final perm = _Perm(allowedNow: false, grant: true);
    final c = await pump(t, perm);
    await t.tap(find.text('every'));
    await t.pumpAndSettle();
    expect(perm.asked, 1);
    expect(c.read(nbReminderPrefsProvider).everyNight, isTrue);
  });

  testWidgets('refused: switch stays OFF + clear message + Settings button', (
    t,
  ) async {
    final perm = _Perm(allowedNow: false, grant: false);
    final c = await pump(t, perm);
    await t.tap(find.text('tonight'));
    await t.pumpAndSettle();
    expect(perm.asked, 1);
    expect(c.read(nbReminderPrefsProvider).remindOn(day), isFalse);
    expect(
      find.text(
        "Notifications are off for Fhemt, so the reminder can't ring. "
        'Turn them on in Settings.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Settings'));
    await t.pumpAndSettle();
    expect(perm.settings, 1);

    await t.tap(find.text('every'));
    await t.pumpAndSettle();
    expect(c.read(nbReminderPrefsProvider).everyNight, isFalse);
  });

  test('Night Battle notifications use a HIGH importance channel', () {
    final a = nbNotificationDetails('Night Battle', 'x').android!;
    expect(a.channelId, nbChannelId);
    expect(a.importance, Importance.high);
    expect(a.priority, Priority.high);
    expect(nbChannelId, isNot(nbOldChannelId));
  });
}
