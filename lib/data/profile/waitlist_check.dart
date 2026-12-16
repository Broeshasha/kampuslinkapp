import '../notif_v2/notif_channels.dart' show kNotifV2;
import 'package:kampuslink/core/theme/palette.dart';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/logging/logger.dart';
import '../../core/supabase/supabase_bootstrap.dart';
import '../reminders/exact_reminders.dart'
    show exactTask, runExactRemindersTask;
import '../reminders/reminder_notifier.dart'
    show reminderLargeIcon, reminderSmallIcon;
import 'offers.dart';

/// Daily background check for waitlisted students (network required,
/// battery-friendly WorkManager job): when their speciality (+ year) is
/// offered, one local notification; tapping it opens onboarding with that
/// speciality pre-selected. Stopped after onboarding.
const waitlistTask = 'kampuslink.waitlist_check';
const waitlistPayload = 'waitlist';
const waitlistNotifiedKey = 'waitlist_notified_v1';
const _waitlistNotificationId = 7200;

/// University = FROZEN (founder, Dec 2026): only a bac stream (GE, LP, LE)
/// can open now; an old university waitlist entry is never announced (its
/// tap would lead to a bac-only onboarding).
bool waitlistNowOffered(OnboardingOffers offers, WaitlistEntry? entry) =>
    entry != null &&
    entry.specialityId != null &&
    // opened = its first subject is published
    offers.bacStreams.any((b) => b.id == entry.specialityId && b.active);

({String title, String body}) waitlistTexts(
  String lang,
  String name,
) => switch (lang) {
  'ar' => (
    title:
        '$name \u0645\u062a\u0648\u0641\u0631 \u0627\u0644\u0622\u0646 \u0639\u0644\u0649 \u0641\u0647\u0645\u062a',
    body: '\u0627\u0636\u063a\u0637 \u0644\u0627\u062e\u062a\u064a\u0627\u0631 \u0633\u0646\u062a\u0643 \u0648\u0627\u0644\u0628\u062f\u0621.',
  ),
  'en' => (
    title: '$name is now on Fhemt',
    body: 'Tap to choose your year and start.',
  ),
  _ => (
    title: '$name est maintenant sur Fhemt',
    body: 'Appuie pour choisir ton ann\u00e9e et commencer.',
  ),
};

/// Runs in a background isolate (WorkManager).
@pragma('vm:entry-point')
void waitlistCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    // Notifications V2: an old build's job that fires before the one-time
    // migration cancelled it does nothing
    if (kNotifV2) return true;
    try {
      if (task == exactTask) {
        await runExactRemindersTask(); // Night Battle reminders (daily)
        return true;
      }
      await runWaitlistCheck();
    } catch (_) {
      // Never fail the job: it simply runs again tomorrow.
    }
    return true;
  });
}

Future<void> runWaitlistCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final entry = readWaitlist(prefs);
  if (entry == null || (prefs.getBool(waitlistNotifiedKey) ?? false)) {
    return;
  }
  final client = await initSupabase();
  if (client == null || client.auth.currentSession == null) {
    return;
  }
  final raw = await client
      .rpc('get_onboarding_options')
      .timeout(const Duration(seconds: 30));
  if (raw is! Map) {
    return;
  }
  final offers = OnboardingOffers.fromMap(raw.cast<String, dynamic>());
  if (!waitlistNowOffered(offers, entry)) {
    return;
  }
  final texts = waitlistTexts(
    prefs.getString('ui_language') ?? 'fr',
    entry.name,
  );
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('@drawable/$reminderSmallIcon'),
    ),
  );
  await plugin.show(
    _waitlistNotificationId,
    texts.title,
    texts.body,
    const NotificationDetails(
      android: AndroidNotificationDetails(
        'kampuslink_news',
        'Fhemt',
        importance: Importance.defaultImportance,
        icon: reminderSmallIcon,
        largeIcon: DrawableResourceAndroidBitmap(reminderLargeIcon),
        color: FPalette.legacyBlue,
      ),
    ),
    payload: waitlistPayload,
  );
  await prefs.setBool(waitlistNotifiedKey, true);
}

bool _workmanagerReady = false;

Future<void> _initWorkmanager() async {
  if (_workmanagerReady) {
    return;
  }
  await Workmanager().initialize(waitlistCallbackDispatcher);
  _workmanagerReady = true;
}

/// After join_waitlist (and at each start while waitlisted).
Future<void> scheduleWaitlistCheck() async {
  if (kNotifV2) return;
  if (kIsWeb) {
    return;
  }
  try {
    await _initWorkmanager();
    await Workmanager().registerPeriodicTask(
      waitlistTask,
      waitlistTask,
      frequency: const Duration(hours: 24),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  } catch (error) {
    appLog.warn('waitlist check not scheduled ($error)');
  }
}

/// After onboarding (or when there is nothing to wait for).
Future<void> cancelWaitlistCheck() async {
  if (kIsWeb) {
    return;
  }
  try {
    await _initWorkmanager();
    await Workmanager().cancelByUniqueName(waitlistTask);
  } catch (error) {
    appLog.warn('waitlist check not cancelled ($error)');
  }
}

/// Start of the app: the job runs only while there is a waitlist entry
/// not yet notified.
/// B12 (A-24): WorkManager is started only when a job exists or existed:
/// most students never join a waitlist and pay nothing at start.
const waitlistJobKey = 'waitlist_job_scheduled';

Future<void> syncWaitlistCheck(SharedPreferences prefs) async {
  // Notifications V2 (decision 13): no waitlist job in this build (the
  // one-time migration cancels the old one)
  if (kNotifV2) return;
  final waiting =
      readWaitlist(prefs) != null &&
      !(prefs.getBool(waitlistNotifiedKey) ?? false);
  if (waiting) {
    await scheduleWaitlistCheck();
    await prefs.setBool(waitlistJobKey, true);
  } else if ((prefs.getBool(waitlistJobKey) ?? false) ||
      readWaitlist(prefs) != null) {
    // (an entry already notified may still have a job from an older build)
    await cancelWaitlistCheck();
    await prefs.remove(waitlistJobKey);
  }
}
