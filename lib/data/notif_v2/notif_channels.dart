import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, immutable;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/logging/logger.dart';
import '../profile/waitlist_check.dart' show waitlistCallbackDispatcher;
import '../reminders/nb_reminder_runner.dart' show nbTopicsKey;

/// Notifications V2 (docs/claude/NOTIF_V2_DECISIONS.md): THIS build gets every
/// notification as a server push (kl-push). The phone schedules nothing:
/// no study reminders, no Night Battle alarms, no WorkManager jobs, no
/// waitlist job. flutter_local_notifications only creates the 5 channels.
/// Play 1.4.0 is old code and keeps its own behaviour.
///
/// One compile-time switch (not a server flag: the server can never turn
/// the old local planner back on in this build). Tests override
/// [notifV2Provider] to check the old paths.
const kNotifV2 = true;

final notifV2Provider = Provider<bool>((ref) => kNotifV2);

/// Protocol version sent with the token (push_tokens.notif_v): 3 = this build.
const notifProtocolV = 3;

/// The sound of every channel: android/app/src/main/res/raw/fhemt_chime.wav
/// (= docs/claude/sounds/chime_c_three_notes.wav, FINAL founder pick 16 Dec; kept in release
/// by res/raw/keep_kampuslink.xml). Same name as fcm.js `sound`.
const notifSound = 'fhemt_chime';

@immutable
class NotifChannelDef {
  const NotifChannelDef(this.id, this.pref, this.high, this.names);

  /// Android channel id = fcm.js KIND_CHANNEL value (never change: a
  /// channel's sound is fixed once created).
  final String id;

  /// The get/set_notif_prefs key of the switch it belongs to (1:1).
  final String pref;

  /// true = IMPORTANCE_HIGH (heads-up), else DEFAULT (design section 11).
  final bool high;

  /// ar / fr / en names. ar + fr: NEEDS NATIVE CHECK.
  final Map<String, String> names;

  String name(String lang) => names[lang] ?? names['en']!;
}

/// The 5 channels, in the order of the settings screen. Ids checked against
/// backend/workers/kl-push/fcm.js KIND_CHANNEL (test/data/notif_v2_test.dart).
const notifChannels = [
  NotifChannelDef('study_v3', 'study', false, {
    'ar': 'تذكير المراجعة', // NEEDS NATIVE CHECK
    'fr': "Rappels d'étude", // NEEDS NATIVE CHECK
    'en': 'Study reminders',
  }),
  NotifChannelDef('channels_v3', 'channels', false, {
    'ar': 'أسئلة القنوات', // NEEDS NATIVE CHECK
    'fr': 'Questions des chaînes', // NEEDS NATIVE CHECK
    'en': 'Channel questions',
  }),
  NotifChannelDef('night_battle_v3', 'nb', true, {
    'ar': 'سهرة المنافسة', // NEEDS NATIVE CHECK
    'fr': 'Night Battle',
    'en': 'Night Battle',
  }),
  NotifChannelDef('challenges_v3', 'challenges', true, {
    'ar': 'نتائج التحديات', // NEEDS NATIVE CHECK
    'fr': 'Résultats des défis', // NEEDS NATIVE CHECK
    'en': 'Challenge results',
  }),
  NotifChannelDef('announcements_v3', 'announcements', false, {
    'ar': 'إعلانات فهمت', // NEEDS NATIVE CHECK
    'fr': 'Annonces de Fhemt', // NEEDS NATIVE CHECK
    'en': 'News from Fhemt',
  }),
];

/// The social alerts (Study Buddy, reactions, new followers). NOT one of the
/// 5 above: made only when the student turns one on (social_prefs.dart), so
/// nothing new shows in the phone's settings before. Id = kl-push social.js.
const socialNotifChannel = NotifChannelDef('social_v3', 'social', false, {
  'ar': 'رفقاء الدراسة', // TODO(native-check): "Study buddies"
  'fr': 'Study buddies et amis',
  'en': 'Study buddies and friends',
});

/// Channels of the old builds, deleted ONCE by the migration (explicit list:
/// study reminders + server pushes of 1.4.0, Night Battle v1 / v2, waitlist).
const oldNotifChannelIds = [
  'study_reminders',
  'night_battle',
  'night_battle_v2',
  'kampuslink_news',
];

/// kl-live Night Battle topics the test builds subscribed to (dropped once).
const oldNbTopics = ['nb_shared', 'nb_se', 'nb_m', 'nb_mtm'];

/// The app's CURRENT language: the student's choice, else the phone's
/// first supported language, else French (same rule as the UI).
String currentNotifLang(Locale? chosen, [List<Locale>? phone]) {
  if (chosen != null && supportedLanguageCodes.contains(chosen.languageCode)) {
    return chosen.languageCode;
  }
  return resolveLocale(phone ?? _phoneLocales(), const []).languageCode;
}

List<Locale> _phoneLocales() {
  try {
    return PlatformDispatcher.instance.locales;
  } catch (_) {
    return const [];
  }
}

/// What the app asks the phone (a fake in tests). Every method never throws.
abstract interface class NotifPlatform {
  Future<void> createChannel(NotifChannelDef c, String lang);
  Future<void> deleteChannel(String id);

  /// Cancels every shown + scheduled local notification of this app.
  Future<void> cancelAllLocal();

  /// Cancels every WorkManager job of this app (old re-plan + waitlist).
  Future<void> cancelAllJobs();

  /// true / false; null = unknown (not Android).
  Future<bool?> notificationsAllowed();

  /// Our channel ids the student turned off in Android settings.
  Future<List<String>> blockedChannels();
}

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class AndroidNotifPlatform implements NotifPlatform {
  AndroidFlutterLocalNotificationsPlugin? get _a => FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> createChannel(NotifChannelDef c, String lang) async {
    if (!_android) return;
    try {
      await _a?.createNotificationChannel(
        AndroidNotificationChannel(
          c.id,
          c.name(lang),
          importance: c.high ? Importance.high : Importance.defaultImportance,
          sound: const RawResourceAndroidNotificationSound(notifSound),
        ),
      );
    } catch (e) {
      appLog.warn('notif channel ${c.id}: $e');
    }
  }

  @override
  Future<void> deleteChannel(String id) async {
    if (!_android) return;
    try {
      await _a?.deleteNotificationChannel(id);
    } catch (_) {}
  }

  @override
  Future<void> cancelAllLocal() async {
    if (!_android) return;
    try {
      await FlutterLocalNotificationsPlugin().cancelAll();
    } catch (e) {
      appLog.warn('notif migration cancelAll: $e');
    }
  }

  @override
  Future<void> cancelAllJobs() async {
    if (!_android) return;
    try {
      await Workmanager().initialize(waitlistCallbackDispatcher);
      await Workmanager().cancelAll();
    } catch (e) {
      appLog.warn('notif migration jobs: $e');
    }
  }

  @override
  Future<bool?> notificationsAllowed() async {
    if (!_android) return null;
    try {
      return await _a?.areNotificationsEnabled();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<String>> blockedChannels() async {
    if (!_android) return const [];
    try {
      final all = await _a?.getNotificationChannels() ?? const [];
      final ours = {for (final c in notifChannels) c.id, socialNotifChannel.id};
      return [
        for (final c in all)
          if (ours.contains(c.id) && c.importance == Importance.none) c.id,
      ]..sort();
    } catch (_) {
      return const [];
    }
  }
}

final notifPlatformProvider = Provider<NotifPlatform>((ref) => AndroidNotifPlatform());

/// Design 11: the 5 channels at EVERY start (before Firebase) and on a
/// language change (Android keeps the sound; only the names change).
Future<void> createNotifChannels(NotifPlatform p, String lang) async {
  for (final c in notifChannels) {
    await p.createChannel(c, lang);
  }
}

const notifMigratedKey = 'notif_v2_migrated_v1';
const notifTopicsDroppedKey = 'notif_v2_topics_dropped_v1';

/// The one-time step on the first start of this build: cancel everything
/// the old build planned on the phone and delete its channels. Returns
/// true when it ran now (false = already done before).
Future<bool> runNotifMigration(SharedPreferences prefs, NotifPlatform p) async {
  if (prefs.getBool(notifMigratedKey) ?? false) return false;
  await p.cancelAllLocal();
  await p.cancelAllJobs();
  for (final id in oldNotifChannelIds) {
    await p.deleteChannel(id);
  }
  await prefs.setBool(notifMigratedKey, true);
  appLog.info('notif v2: migration done');
  return true;
}

/// Start of the app (main.dart, before Firebase): migration once, then the
/// 5 channels. Never throws.
Future<void> notifStartup(SharedPreferences prefs, NotifPlatform p, String lang) async {
  try {
    await runNotifMigration(prefs, p);
    await createNotifChannels(p, lang);
  } catch (e) {
    appLog.warn('notif startup: $e');
  }
}

/// Migration part 2, once Firebase is up: leave the old Night Battle topics
/// (the server push replaces them). [unsubscribe] never blocks long.
Future<void> dropOldNbTopics(
  SharedPreferences prefs,
  Future<void> Function(String topic) unsubscribe,
) async {
  if (prefs.getBool(notifTopicsDroppedKey) ?? false) return;
  final topics = {...oldNbTopics, ...?prefs.getStringList(nbTopicsKey)};
  for (final t in topics) {
    try {
      await unsubscribe(t).timeout(const Duration(seconds: 10));
    } catch (_) {
      return; // budget phones: subscribeToTopic can hang; try next start
    }
  }
  await prefs.remove(nbTopicsKey);
  await prefs.setBool(notifTopicsDroppedKey, true);
}
