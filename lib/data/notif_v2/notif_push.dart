import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/connectivity/connectivity.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/logging/logger.dart';
import '../providers.dart' show kampusApiProvider;
import '../reminders/exact_plan.dart' show algiersDayKey;
import 'notif_channels.dart';

// ------------------------------------------------------------------ server

/// The 4 app RPCs of SQL 151 (a fake in tests). Every answer is `{ok, ...}`;
/// a network error throws (the caller keeps its queue).
abstract interface class NotifApi {
  Future<Map<String, dynamic>> registerToken({
    required String token,
    required String lang,
    required bool? perm,
    required List<String> blocked,
    int? build,
  });
  Future<Map<String, dynamic>> getPrefs();
  Future<Map<String, dynamic>> setPrefs(Map<String, dynamic> patch);
  Future<Map<String, dynamic>> events(List<Map<String, dynamic>> events);
}

class SupabaseNotifApi implements NotifApi {
  SupabaseNotifApi(this._rpc);

  final Future<Map<String, dynamic>> Function(String, [Map<String, dynamic>?]) _rpc;

  @override
  Future<Map<String, dynamic>> registerToken({
    required String token,
    required String lang,
    required bool? perm,
    required List<String> blocked,
    int? build,
  }) => _rpc('register_push_token_v2', {
    'p_token': token,
    'p_platform': 'android',
    'p_notif_v': notifProtocolV,
    'p_app_build': build,
    'p_lang': lang,
    'p_perm': perm,
    'p_blocked': blocked,
  });

  @override
  Future<Map<String, dynamic>> getPrefs() => _rpc('get_notif_prefs');

  @override
  Future<Map<String, dynamic>> setPrefs(Map<String, dynamic> patch) =>
      _rpc('set_notif_prefs', {'p': patch});

  @override
  Future<Map<String, dynamic>> events(List<Map<String, dynamic>> events) =>
      _rpc('notif_events', {'p_events': events});
}

/// null = no backend yet (Supabase starts in the background) or signed out.
final notifApiProvider = Provider<NotifApi?>((ref) {
  final api = ref.watch(kampusApiProvider);
  return api == null ? null : SupabaseNotifApi(api.notifRpc);
});

// ------------------------------------------------------------------ token

const notifTokenMarkKey = 'notif_v2_token_mark_v1';

/// What the server knows about this phone; sent again only when something
/// changed, else at most once a day (design 12). Pure, tested.
String notifTokenMark({
  required String uid,
  required String token,
  required String lang,
  required bool? perm,
  required List<String> blocked,
  required int? build,
  required String day,
}) {
  final h = sha256.convert(utf8.encode('$uid|$token|$lang|$perm|${blocked.join(',')}|$build'));
  // the token itself never sits in the prefs: only a hash + the day
  return '$h|$day';
}

/// One registration pass (pure, tested). Returns what it did:
/// `no_token` | `same` | `sent` | `refused:<error>`. A network error throws.
Future<String> notifTokenStep({
  required SharedPreferences prefs,
  required String uid,
  required Future<String?> Function() getToken,
  required String lang,
  required bool? perm,
  required List<String> blocked,
  required int? build,
  required DateTime now,
  required NotifApi api,
}) async {
  final token = await getToken();
  if (token == null || token.isEmpty) return 'no_token';
  final mark = notifTokenMark(
    uid: uid,
    token: token,
    lang: lang,
    perm: perm,
    blocked: blocked,
    build: build,
    day: algiersDayKey(now),
  );
  if (prefs.getString(notifTokenMarkKey) == mark) return 'same';
  final r = await api.registerToken(
    token: token,
    lang: lang,
    perm: perm,
    blocked: blocked,
    build: build,
  );
  if (r['ok'] != true) return 'refused:${r['error']}';
  await prefs.setString(notifTokenMarkKey, mark);
  return 'sent';
}

bool _firebaseUp() {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Every signed-in Android phone of this build registers its token, also
/// with notifications off (notif_perm=false: stats only, never sent to).
/// Called on start, Firebase ready, sign-in, backend ready, resume, token
/// refresh, language change, permission change. Never throws.
Future<String> syncNotifToken(Ref ref, {bool force = false}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 'not_android';
  final uid = ref.read(authControllerProvider).userId;
  final api = ref.read(notifApiProvider);
  if (uid == null || api == null) return 'not_ready';
  if (!ref.read(isOnlineProvider) || !_firebaseUp()) return 'not_ready';
  final prefs = ref.read(sharedPrefsProvider);
  if (force) await prefs.remove(notifTokenMarkKey);
  final platform = ref.read(notifPlatformProvider);
  try {
    final r = await notifTokenStep(
      prefs: prefs,
      uid: uid,
      getToken: () => FirebaseMessaging.instance.getToken().timeout(const Duration(seconds: 10)),
      lang: currentNotifLang(ref.read(localeControllerProvider)),
      perm: await platform.notificationsAllowed(),
      blocked: await platform.blockedChannels(),
      build: int.tryParse(ref.read(packageInfoProvider).value?.buildNumber ?? ''),
      now: DateTime.now(),
      api: api,
    );
    if (r.startsWith('refused')) appLog.warn('notif token: $r');
    return r;
  } catch (e) {
    appLog.warn('notif token: ${e.runtimeType}');
    return 'error';
  }
}

final notifTokenSyncProvider = Provider<Future<String> Function({bool force})>(
  (ref) => ({bool force = false}) => syncNotifToken(ref, force: force),
);

// ------------------------------------------------------------------ events

const notifEventsKey = 'notif_v2_events_v1';
const _maxQueued = 200;
const _batch = 50; // SQL 151: max 50 per call

/// opened / dismissed / received (with the push's sid), nb_lobby,
/// study_start: kept on the phone (offline-safe) and sent in batches with
/// the normal sync. Never more than 200 waiting (oldest dropped).
class NotifEvents {
  NotifEvents(this._prefs, this._api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final SharedPreferences _prefs;
  final NotifApi? Function() _api;
  final DateTime Function() _clock;
  Future<void>? _flushing;

  List<Map<String, dynamic>> pending() {
    try {
      final v = jsonDecode(_prefs.getString(notifEventsKey) ?? '[]');
      return [for (final e in v as List) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<Map<String, dynamic>> q) => q.isEmpty
      ? _prefs.remove(notifEventsKey)
      : _prefs.setString(notifEventsKey, jsonEncode(q));

  /// [type] opened | dismissed | received need [sid] (the push row); without
  /// a valid sid they are ignored. nb_lobby: once per Algiers day.
  Future<void> add(String type, {String? sid}) async {
    final now = _clock();
    final q = pending();
    final ev = <String, dynamic>{'type': type, 'at': now.toUtc().toIso8601String()};
    if (const {'opened', 'dismissed', 'received'}.contains(type)) {
      final id = int.tryParse(sid ?? '');
      if (id == null || id <= 0) return;
      ev['sid'] = id;
      if (q.any((e) => e['type'] == type && e['sid'] == id)) return;
    } else if (type == 'nb_lobby') {
      final day = algiersDayKey(now);
      if (_prefs.getString('notif_v2_nb_lobby_day') == day) return;
      await _prefs.setString('notif_v2_nb_lobby_day', day);
    }
    q.add(ev);
    while (q.length > _maxQueued) {
      q.removeAt(0);
    }
    await _save(q);
    unawaited(flush());
  }

  /// Sends what waits (50 per call). Offline / error: kept for next time.
  Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    while (true) {
      final api = _api();
      final q = pending();
      if (api == null || q.isEmpty) return;
      final part = q.take(_batch).toList();
      try {
        final r = await api.events(part);
        // bad_events / too_many: these rows can never pass; drop them
        if (r['ok'] != true && r['error'] == 'signed_out') return;
      } catch (_) {
        return; // offline: keep
      }
      final left = pending();
      await _save(left.sublist(part.length < left.length ? part.length : left.length));
    }
  }
}

final notifEventsProvider = Provider<NotifEvents>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  return NotifEvents(prefs, () => ref.read(isOnlineProvider) ? ref.read(notifApiProvider) : null);
});

// ------------------------------------------------------------------ tap routing

final _code = RegExp(r'^/c/[A-Za-z0-9]{6}$');
final _channel = RegExp(r'^/channels(/[a-z0-9-]{2,40})?$');
final _question = RegExp(r'^/question/[1-9][0-9]{0,9}$');
const _plain = {'/daily5', '/nb', '/play', '/modules', '/profile', '/reels', '/profile/notifications'};

/// A route a push may open (fcm.js routeOf + the founder's broadcast routes,
/// same characters as kl-home appRoute). Home = null (the app just opens).
bool isPushRoute(String? r) {
  if (r == null || r.length > 200) return false;
  final path = r.split('?').first;
  return _plain.contains(path) ||
      _code.hasMatch(path) ||
      _channel.hasMatch(path) ||
      _question.hasMatch(path) ||
      RegExp(r'^/modules/[0-9]{1,9}$').hasMatch(path);
}

/// Where a tapped push opens the app. V2 pushes carry `route`; older test
/// builds' pushes carry `kind` (+ question_id / channel). null = Home.
String? notifRouteFrom(Map<String, dynamic> data) {
  final r = data['route'];
  if (r is String) return isPushRoute(r) ? r : null;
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

/// A tapped push's target, also in the prefs: a cold start that dies before
/// the router is ready (or before sign-in finished) still opens it next time
/// (for 30 minutes).
const notifPendingKey = 'notif_v2_pending_route_v1';
const _pendingTtl = Duration(minutes: 30);

/// Set by a push tap; the router opens it (also on a cold start).
final notifTapRoute = ValueNotifier<String?>(null);

Future<void> storePendingRoute(SharedPreferences prefs, String route, DateTime now) =>
    prefs.setString(notifPendingKey, '${now.millisecondsSinceEpoch}|$route');

/// The stored target if still fresh (else it is removed). Pure, tested.
String? readPendingRoute(SharedPreferences prefs, DateTime now) {
  final v = prefs.getString(notifPendingKey);
  if (v == null) return null;
  final i = v.indexOf('|');
  final at = int.tryParse(i < 0 ? '' : v.substring(0, i));
  final route = i < 0 ? null : v.substring(i + 1);
  if (at == null || !isPushRoute(route) ||
      now.difference(DateTime.fromMillisecondsSinceEpoch(at)) > _pendingTtl) {
    unawaited(prefs.remove(notifPendingKey));
    return null;
  }
  return route;
}

Future<void> clearPendingRoute(SharedPreferences prefs) => prefs.remove(notifPendingKey);

/// A push was tapped (background or killed app). Records `opened`, saves
/// the target, hands it to the router.
Future<void> handleNotifOpen(
  Map<String, dynamic> data,
  SharedPreferences prefs,
  NotifEvents events, {
  DateTime? now,
}) async {
  Analytics.log('push_open', {'kind': '${data['kind'] ?? 'push'}'});
  unawaited(events.add('opened', sid: data['sid']?.toString()));
  final route = notifRouteFrom(data);
  if (route == null) return;
  await storePendingRoute(prefs, route, now ?? DateTime.now());
  notifTapRoute.value = route;
}

// ------------------------------------------------------------------ foreground banner

/// A push that arrives while the app is open (Android shows nothing then):
/// the app shows a small banner ([NotifBannerHost] listens).
class NotifBannerData {
  const NotifBannerData(this.title, this.body, this.data);
  final String title;
  final String body;
  final Map<String, dynamic> data;
}

final notifBanner = ValueNotifier<NotifBannerData?>(null);

void handleNotifForeground(RemoteMessage m, NotifEvents events) {
  final n = m.notification;
  unawaited(events.add('received', sid: m.data['sid']?.toString()));
  if (n == null) return;
  notifBanner.value = NotifBannerData(n.title ?? 'Fhemt', n.body ?? '', Map<String, dynamic>.from(m.data));
}

var _wired = false;

/// main.dart, once Firebase is ready: foreground banner, taps (background +
/// cold start, independent of sign-in and network), token refresh, the old
/// Night Battle topics dropped once.
void wireNotifPush(ProviderContainer c) {
  if (_wired || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  if (!_firebaseUp()) return;
  _wired = true;
  final prefs = c.read(sharedPrefsProvider);
  final events = c.read(notifEventsProvider);
  FirebaseMessaging.onMessage.listen((m) => handleNotifForeground(m, events));
  FirebaseMessaging.onMessageOpenedApp.listen(
    (m) => unawaited(handleNotifOpen(m.data, prefs, events)),
  );
  // cold start from a tap: the message waits here until asked once
  unawaited(() async {
    try {
      final m = await FirebaseMessaging.instance.getInitialMessage();
      if (m != null) await handleNotifOpen(m.data, prefs, events);
    } catch (e) {
      appLog.warn('push initial: $e');
    }
  }());
  FirebaseMessaging.instance.onTokenRefresh.listen(
    (_) => unawaited(c.read(notifTokenSyncProvider)(force: true)),
  );
  unawaited(dropOldNbTopics(prefs, FirebaseMessaging.instance.unsubscribeFromTopic));
  unawaited(c.read(notifTokenSyncProvider)());
}
