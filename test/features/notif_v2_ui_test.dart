import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/sync_triggers.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart';
import 'package:kampuslink/data/notif_v2/notif_push.dart';
import 'package:kampuslink/data/push/push_registration.dart';
import 'package:kampuslink/data/reminders/exact_reminders.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:kampuslink/data/reminders/phone_power.dart';
import 'package:kampuslink/features/night_battle/nb_remind.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/notif_v2/notif_banner.dart';
import 'package:kampuslink/features/reminders/notif_permission.dart';
import 'package:kampuslink/features/notif_v2/notif_settings_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notif_v2_test.dart' show FakeApi, FakePlatform;

Widget _app(Widget child, List<Override> overrides, {Locale locale = const Locale('en')}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: child,
  ),
);

final _log = <String>[];

class _Reminders extends ReminderController {
  @override
  ReminderState? build() => null;
  @override
  Future<void> start() async => _log.add('reminders.start');
  @override
  Future<void> refreshPlan() async => _log.add('reminders.refreshPlan');
  @override
  Future<void> appOpened() async => _log.add('reminders.appOpened');
  @override
  Future<void> syncWithServer() async {}
}

class _Exact extends ExactRemindersController {
  @override
  Future<void> start() async => _log.add('exact.start');
  @override
  Future<void> recheckExact() async {}
}

class _Sync extends SyncController {
  @override
  Future<void> syncNow({bool force = false, bool auto = false}) async {}
}

class _Perm implements NotifPermission {
  _Perm(this.now, this.grant);
  bool now;
  final bool grant;
  int asked = 0, settings = 0;
  @override
  Future<bool?> allowed() async => now;
  @override
  Future<bool> request() async {
    asked++;
    now = grant;
    return grant;
  }
  @override
  Future<void> openSettings() async => settings++;
}

class _Power implements PhonePower {
  _Power(this.brand);
  final String brand;
  @override
  Future<PowerStatus?> status() async => PowerStatus(optimised: true, brand: brand, sdk: 34);
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<bool?> notificationsAllowed() async => true;
  @override
  Future<void> ensureNotifications() async {}
}

class _LowEnd extends DeviceLowEnd {
  @override
  bool build() => false;
}

void main() {
  late SharedPreferences prefs;
  late FakeApi api;
  late FakePlatform platform;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = FakeApi();
    platform = FakePlatform();
  });

  List<Override> base() => [
    sharedPrefsProvider.overrideWithValue(prefs),
    isOnlineProvider.overrideWithValue(true),
    notifApiProvider.overrideWithValue(api),
    notifPlatformProvider.overrideWithValue(platform),
  ];

  group('settings screen', () {
    testWidgets('5 switches, each independent; pause week shows until when', (t) async {
      await t.pumpWidget(_app(const NotifSettingsPage(), base()));
      await t.pumpAndSettle();
      for (final k in ['study', 'channels', 'nb', 'challenges', 'announcements']) {
        expect(find.byKey(ValueKey('notif-switch-$k')), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('notif-switch-nb')));
      await t.pumpAndSettle();
      bool on(String k) => t.widget<SwitchListTile>(find.byKey(ValueKey('notif-switch-$k'))).value;
      expect(on('nb'), isFalse);
      expect(['study', 'channels', 'challenges', 'announcements'].map(on), everyElement(isTrue));
      expect(api.patches.last, {'nb': false});
      expect(find.textContaining('Paused until'), findsNothing);
      await t.tap(find.byKey(const ValueKey('notif-pause-week')));
      await t.pumpAndSettle();
      expect(api.patches.last, {'pause_week': true});
      expect(find.textContaining('Paused until'), findsOneWidget);
      expect(on('study'), isTrue); // pause never flips a switch
      expect(api.calls.where((c) => c.startsWith('register')), isEmpty); // token untouched
    });

    testWidgets('phone notifications off: a line + Settings; blocked channel said', (t) async {
      platform
        ..allowed = false
        ..blocked = ['channels_v3'];
      await t.pumpWidget(_app(const NotifSettingsPage(), base(), locale: const Locale('fr')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-phone-off')), findsOneWidget);
      expect(find.text('Coupé dans les réglages du téléphone'), findsOneWidget);
    });
  });

  testWidgets('in-app banner while open: Open routes + opened event, close = dismissed', (t) async {
    await t.pumpWidget(_app(const NotifBannerHost(child: Scaffold(body: SizedBox())), base()));
    notifBanner.value = const NotifBannerData('Fhemt', 'Night Battle at 20:30', {'sid': '9', 'route': '/nb', 'v': '3'});
    await t.pump();
    expect(find.byKey(const ValueKey('notif-banner')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('notif-banner-close')));
    await t.pump();
    expect(find.byKey(const ValueKey('notif-banner')), findsNothing);
    expect(api.sentEvents.single, containsPair('type', 'dismissed'));
    notifBanner.value = const NotifBannerData('Fhemt', 'x', {'sid': '10', 'route': '/daily5', 'v': '3'});
    await t.pump();
    await t.tap(find.byKey(const ValueKey('notif-banner-open')));
    await t.pump();
    expect(notifTapRoute.value, '/daily5');
    expect(api.sentEvents.last, containsPair('type', 'opened'));
    notifTapRoute.value = null;
    await t.pump(const Duration(seconds: 7));
  });

  group('chat OFF for bac', () {
    ProviderContainer box(Map<String, dynamic>? me) => ProviderContainer(
      overrides: [catalogValueProvider.overrideWithValue(me == null ? null : Catalog(me: me))],
    );
    test('bac: no chat; unknown profile: no chat; university (legacy, non-bac): chat kept', () {
      expect(box({'track': 'bac', 'stream': 'se'}).read(chatAllowedProvider), isFalse);
      expect(box(null).read(chatAllowedProvider), isFalse);
      expect(box({'track': 'univ', 'speciality_id': 3}).read(chatAllowedProvider), isTrue);
    });
  });

  group('sync triggers', () {
    List<Override> triggers(bool v2) => [
      sharedPrefsProvider.overrideWithValue(prefs),
      isSignedInProvider.overrideWithValue(true),
      deviceLowEndProvider.overrideWith(_LowEnd.new),
      syncControllerProvider.overrideWith(_Sync.new),
      reminderControllerProvider.overrideWith(_Reminders.new),
      exactRemindersProvider.overrideWith(_Exact.new),
      pushTokenSyncProvider.overrideWithValue(() async => _log.add('token')),
      phase2FlagsProvider.overrideWithValue(const Phase2Flags()),
      notifV2Provider.overrideWithValue(v2),
      notifApiProvider.overrideWithValue(api),
      isOnlineProvider.overrideWithValue(true),
    ];

    testWidgets('V2: no local planning at start or resume; the token is registered', (t) async {
      _log.clear();
      await t.pumpWidget(
        ProviderScope(
          overrides: triggers(true),
          child: const SyncTriggers(child: SizedBox()),
        ),
      );
      await t.pump(const Duration(seconds: 2));
      // (only "resumed": "paused" saves the Home feed, which opens the real
      // database in this bare test; that path is the same in both builds)
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(_log.where((l) => l.startsWith('reminders') || l.startsWith('exact')), isEmpty);
      expect(_log, contains('token'));
    });

    testWidgets('old build path unchanged (switch off)', (t) async {
      _log.clear();
      await t.pumpWidget(
        ProviderScope(
          overrides: triggers(false),
          child: const SyncTriggers(child: SizedBox()),
        ),
      );
      await t.pump(const Duration(seconds: 2));
      expect(_log, containsAll(['reminders.start', 'exact.start']));
    });
  });

  group('permission at a moment (Night Battle «Remind me»)', () {
    final day = DateTime.now().toIso8601String().substring(0, 10);
    Future<ProviderContainer> pump(WidgetTester t, _Perm perm, {String brand = 'samsung'}) async {
      late ProviderContainer c;
      await t.pumpWidget(
        _app(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                c = ProviderScope.containerOf(context);
                return TextButton(
                  onPressed: () => setNbRemindTonight(context, ref, day: day, on: true),
                  child: const Text('tonight'),
                );
              },
            ),
          ),
          [
            ...base(),
            notifPermissionProvider.overrideWithValue(perm),
            phonePowerProvider.overrideWithValue(_Power(brand)),
            notifTokenSyncProvider.overrideWithValue(({bool force = false}) async => 'sent'),
          ],
        ),
      );
      return c;
    }

    testWidgets('reason sheet first, then Android; Allow -> on; battery help once (Tecno)', (t) async {
      final perm = _Perm(false, true);
      final c = await pump(t, perm, brand: 'tecno');
      await t.tap(find.text('tonight'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-reason')), findsOneWidget);
      expect(perm.asked, 0); // nothing before the student's answer
      await t.tap(find.byKey(const ValueKey('notif-allow')));
      await t.pumpAndSettle();
      expect(perm.asked, 1);
      expect(find.byKey(const ValueKey('notif-battery')), findsOneWidget);
      await t.tap(find.text('Later'));
      await t.pumpAndSettle();
      expect(c.read(nbReminderPrefsProvider).remindOn(day), isTrue);
      // allowed now: no sheet, no battery help again
      await t.tap(find.text('tonight'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-reason')), findsNothing);
      expect(find.byKey(const ValueKey('notif-battery')), findsNothing);
    });

    testWidgets('Not now -> stays off; asked again within 3 days = only a Settings message', (t) async {
      final perm = _Perm(false, false);
      final c = await pump(t, perm);
      await t.tap(find.text('tonight'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('notif-not-now')));
      await t.pumpAndSettle();
      expect(perm.asked, 0);
      expect(c.read(nbReminderPrefsProvider).remindOn(day), isFalse);
      await t.tap(find.text('tonight'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-reason')), findsNothing);
      expect(find.byKey(const ValueKey('notif-off')), findsOneWidget);
      expect(c.read(nbReminderPrefsProvider).remindOn(day), isFalse);
    });
  });
}
