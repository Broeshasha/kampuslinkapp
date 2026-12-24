import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, ValueNotifier;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../providers.dart';
import '../../features/night_battle/nb_reminder_pref.dart';
import '../reminders/exact_plan.dart' show algiersDayKey;
import '../reminders/exact_reminders.dart' show serverNudgesOffKey;
import '../reminders/nb_server_reminder.dart' show nbServerMode;
import '../reminders/reminder_controller.dart';
import '../reminders/reminder_notifier.dart';
import '../../core/net/host_fallback.dart';
import '../notif_v2/notif_channels.dart' show notifV2Provider;
import '../notif_v2/notif_push.dart' show syncNotifToken, notifTokenSyncProvider;

/// MOT-3 PUSH: the phone gives its Firebase token to the server so the
/// kl-push Worker can remind students whose phone killed the local
/// reminders. Sent again only when the token or the account changes.
/// Reminders off -> token removed (the server also checks "stop").
const _sentKey = 'push_token_sent_v1';

/// Founder diagnostics: is a push token saved on the server for [uid]?
/// Only yes / no (the token itself is never shown).
String pushTokenSavedFor(SharedPreferences prefs, String? uid) {
  final mark = prefs.getString(_sentKey);
  if (mark == null) return 'NO (not sent, or removed: reminders off)';
  if (uid == null) return 'yes, but nobody is signed in';
  return mark.startsWith('$uid|') ? 'yes (this account)' : 'NO (saved for another account)';
}
const _testNotificationId = 7300;

/// kl-push Worker test endpoint (SQL 66: push testers only, the server
/// refuses everyone else). Not a secret.
const pushTestUrl = 'https://push.kampus-link.com/test';
StreamSubscription<String>? _refreshSub;
var _openWired = false;

/// Call from widgets: `ref.read(pushTokenSyncProvider)()`.
final pushTokenSyncProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      // a listener may call this while a provider is being built
      await Future<void>.value();
      if (ref.mounted) await syncPushToken(ref);
    } catch (e, st) {
      appLog.error(e, st, reason: 'push token sync');
    }
  },
);

Future<void> syncPushToken(Ref ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  // Notifications V2: every phone registers (register_push_token_v2, with
  // notif_perm), never removed by a reminder switch; taps / banner are wired
  // in main.dart (wireNotifPush). The old path below = old builds only.
  if (ref.read(notifV2Provider)) {
    await syncNotifToken(ref);
    return;
  }
  final uid = ref.read(authControllerProvider).userId;
  final api = ref.read(kampusApiProvider);
  if (uid == null || api == null || !ref.read(isOnlineProvider)) return;
  // D16: Firebase starts after the first frame (main.dart); before that
  // every FirebaseMessaging call throws. main.dart calls this again once
  // Firebase is ready, sign-in / backend ready call it too (sync_triggers).
  if (!_firebaseUp()) return;
  final prefs = ref.read(sharedPrefsProvider);
  // Phase 1 step 2: a student who never chose (no reminder state yet) but
  // allows notifications on the phone gets a token too; only an explicit
  // "reminders off" removes it. The server still checks "stop" / unsubscribed.
  // Never chose + permission not (yet) known -> change nothing (no flapping
  // while the notification plugin is still starting).
  final saved = ref.read(reminderControllerProvider);
  // Switch p2_exact_reminders: "Messages from Fhemt" off = no server push.
  final nudgesOff =
      (prefs.getBool(serverNudgesOffKey) ?? false) && _exactRemindersOn(ref);
  // SQL 129 (D16): a student who asked for the Night Battle reminder keeps
  // the token even with the study reminders off: the server sends that
  // reminder (the comeback / Daily 5 pushes still check "stop" on the server).
  final nbAsked = nbReminderWanted(prefs, DateTime.now());
  final bool? active = nudgesOff
      ? false
      : saved != null
      ? (saved.active || nbAsked)
      : nbAsked
      ? true
      : (await ref.read(reminderNotifierProvider).enabled().catchError((_) => false) ? true : null);
  final r = await guard(
    () => pushTokenStep(
      prefs: prefs,
      uid: uid,
      active: active,
      getToken: () => FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 10)),
      register: api.registerPushToken,
      unregister: api.unregisterPushToken,
    ),
  );
  if (r case Err(:final failure)) appLog.warn('push token: $failure');
  if (!_openWired) {
    _openWired = true;
    // Android does not show a push while the app is open: show the test
    // push ourselves (reminder pushes are useless while studying).
    FirebaseMessaging.onMessage.listen((m) {
      final n = m.notification;
      if (m.data['kind'] != 'test' || n == null) return;
      unawaited(
        FlutterLocalNotificationsPlugin()
            .show(
              _testNotificationId,
              n.title,
              n.body,
              const NotificationDetails(
                android: AndroidNotificationDetails(
                  'study_reminders',
                  'Study reminders',
                  icon: reminderSmallIcon,
                ),
              ),
            )
            .catchError((Object e) => appLog.warn('test push show: $e')),
      );
    });
    void opened(RemoteMessage m) {
      Analytics.log('push_open', {'kind': m.data['kind'] ?? 'push'});
      final target = pushTarget(m.data);
      if (target != null) pendingPushRoute.value = target;
    }

    FirebaseMessaging.onMessageOpenedApp.listen(opened);
    unawaited(
      FirebaseMessaging.instance.getInitialMessage().then((m) {
        if (m != null) opened(m);
      }),
    );
  }
  _refreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((_) async {
    await prefs.remove(_sentKey);
    await syncPushToken(ref);
  });
}

bool _firebaseUp() {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// D16: the token on the server for THIS account (pure, tested in
/// test/data/push_token_test.dart). Sent when the account or the token is
/// new (sign-in, a new account on the phone, FCM token refresh: the mark is
/// "account|token"), removed when reminders are off. [active] null = not
/// known yet: nothing changes. Returns what it did.
Future<String> pushTokenStep({
  required SharedPreferences prefs,
  required String uid,
  required bool? active,
  required Future<String?> Function() getToken,
  required Future<void> Function(String token) register,
  required Future<void> Function(String token) unregister,
}) async {
  if (active == null) return 'unknown';
  final token = await getToken();
  if (token == null || token.isEmpty) return 'no_token';
  if (!active) {
    if (prefs.getString(_sentKey) == null) return 'off';
    await unregister(token);
    await prefs.remove(_sentKey);
    return 'removed';
  }
  final mark = '$uid|$token';
  if (prefs.getString(_sentKey) == mark) return 'same';
  await register(token);
  await prefs.setString(_sentKey, mark);
  return 'sent';
}

/// SQL 129: the student asked for a Night Battle reminder (every night, or
/// a night from today on).
bool nbReminderWanted(SharedPreferences prefs, DateTime now) =>
    nbServerMode(NbReminderPrefs.read(prefs), algiersDayKey(now)).$1 != 'off';

bool _exactRemindersOn(Ref ref) {
  try {
    return ref.read(phase2FlagsProvider).exactReminders;
  } catch (_) {
    return false;
  }
}

/// Where a tapped push opens the app (SQL 83/85 send `kind`). null = the
/// app just opens (Home). A comeback push with a question_id opens that one
/// question (Home if its lesson is not on the phone).
String? pushTarget(Map<String, dynamic> data) {
  switch (data['kind']) {
    case 'daily5' || 'streak_save':
      return '/daily5';
    case 'comeback':
      final id = int.tryParse('${data['question_id'] ?? ''}');
      return id == null || id <= 0 ? null : '/question/$id';
    case 'nb':
      return '/nb';
    case 'channel':
      final c = '${data['channel'] ?? ''}';
      return RegExp(r'^[a-z0-9-]{2,40}$').hasMatch(c) ? '/channels/$c' : null;
  }
  return null;
}

/// Set by a push tap; the router opens it (also on a cold start).
final pendingPushRoute = ValueNotifier<String?>(null);

/// Founder test (hidden: long press on the app version in Profile).
/// Asks the notification permission, saves this phone's token (even with
/// reminders off), then asks kl-push to send a test push to the testers'
/// phones. Returns a short line for the screen; never a token.
Future<String> sendTestPush(WidgetRef ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 'Android only';
  final api = ref.read(kampusApiProvider);
  final jwt = ref.read(authRepositoryProvider).session?.accessToken;
  if (api == null || jwt == null) return 'Sign in first';
  try {
    final allowed = await ref.read(reminderNotifierProvider).requestPermission();
    final token = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 10));
    if (token == null) return 'No Firebase token on this phone';
    if (ref.read(notifV2Provider)) {
      await ref.read(notifTokenSyncProvider)(force: true);
    } else {
      await api.registerPushToken(token);
    }
    final res = await HostFallback.send(
      Uri.parse(pushTestUrl),
      (u) => http.post(u, headers: {'authorization': 'Bearer $jwt'}).timeout(const Duration(seconds: 20)),
    );
    final body = jsonDecode(res.body);
    final map = body is Map ? body : const {};
    final line = map['ok'] == true
        ? 'Sent to ${map['sent']} phone(s). It should arrive in a few seconds.'
        : 'Not sent: ${map['error'] ?? res.statusCode} ${(map['errors'] as List?)?.join(', ') ?? ''}';
    return allowed ? line : '$line\nNotifications are OFF for Fhemt in Android settings.';
  } catch (error) {
    appLog.warn('test push: $error');
    return 'Error: ${error.runtimeType}';
  }
}

/// Before sign-out (still signed in): this phone stops getting pushes for
/// the account that leaves. Never blocks the sign-out.
Future<void> dropPushToken(Future<void> Function(String token) unregister) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final token = await FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 5));
    if (token != null) await unregister(token).timeout(const Duration(seconds: 5));
    await FirebaseMessaging.instance.deleteToken().timeout(const Duration(seconds: 5));
  } catch (error) {
    appLog.warn('push token drop: $error');
  }
}
