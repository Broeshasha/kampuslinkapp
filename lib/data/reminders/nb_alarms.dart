import '../notif_v2/notif_channels.dart' show kNotifV2;
import 'package:kampuslink/core/theme/palette.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../content/content_source.dart' show cdnBaseUrl;
import 'exact_plan.dart';
import 'reminder_notifier.dart' show reminderSmallIcon, reminderLargeIcon;

/// The phone side of the Night Battle reminder (a fake in tests).
abstract interface class NbAlarms {
  /// May the phone ring at an exact minute? (Android 12+: the "Alarms &
  /// reminders" permission; older phones: always.) null = unknown.
  Future<bool?> exactAllowed();

  Future<void> schedule(
    int id,
    DateTime at,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  });

  Future<void> showNow(
    int id,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  });

  Future<void> cancel(int id);

  /// Is notification [id] in the tray right now? (false = unknown)
  Future<bool> isShowing(int id);
}

/// The Android "Alarms & reminders" setting of the app (Android 12+).
Future<bool?> canScheduleExact(FlutterLocalNotificationsPlugin plugin) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    return await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.canScheduleExactNotifications();
  } catch (_) {
    return null;
  }
}

/// Opens the phone's "Alarms & reminders" page for the app (the student
/// decides there). Never throws.
Future<void> openExactAlarmSettings() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestExactAlarmsPermission();
  } catch (_) {}
}

/// Exact when allowed, else inexact (a few minutes late): never crashes
/// when the exact-alarm permission is missing or taken away.
Future<void> zonedScheduleSafe(
  FlutterLocalNotificationsPlugin plugin, {
  required int id,
  required String? title,
  required String? body,
  required tz.TZDateTime at,
  required NotificationDetails details,
  required String? payload,
  required bool wantExact,
}) async {
  final exact = wantExact && (await canScheduleExact(plugin) ?? false);
  try {
    await plugin.zonedSchedule(
      id,
      title,
      body,
      at,
      details,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  } catch (_) {
    if (!exact) rethrow;
    await plugin.zonedSchedule(
      id,
      title,
      body,
      at,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }
}

/// HIGH importance (heads-up + sound: the game starts in 10 minutes). A
/// channel keeps the importance it was created with, so the old
/// 'night_battle' channel (default importance) is replaced, not edited.
const nbChannelId = 'night_battle_v2';
const nbOldChannelId = 'night_battle';

/// flutter_local_notifications. In a background isolate (FCM, WorkManager)
/// it initialises the plugin itself ([initPlugin]); in the app the plugin
/// is initialised by ReminderController (its tap handler must stay).
class LocalNbAlarms implements NbAlarms {
  LocalNbAlarms({this.initPlugin = true});

  final bool initPlugin;
  final _plugin = FlutterLocalNotificationsPlugin();
  tz.Location? _algiers;

  Future<bool> _ready() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    if (_algiers != null) return true;
    tzdata.initializeTimeZones();
    _algiers = tz.getLocation('Africa/Algiers');
    // Every time is converted with the explicit Algiers zone; tz.local is set
    // too so no code path can fall back to UTC (diagnostics show it).
    tz.setLocalLocation(_algiers!);
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.deleteNotificationChannel(nbOldChannelId);
    } catch (_) {}
    if (initPlugin) {
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings(
            '@drawable/$reminderSmallIcon',
          ),
        ),
      );
    }
    return true;
  }

  NotificationDetails _details(String name, String description) =>
      nbNotificationDetails(name, description);

  @override
  Future<bool?> exactAllowed() async {
    if (!await _ready()) return null;
    return canScheduleExact(_plugin);
  }

  @override
  Future<void> schedule(
    int id,
    DateTime at,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async {
    if (kNotifV2) return; // Notifications V2: no local Night Battle alarm
    if (!await _ready()) return;
    await zonedScheduleSafe(
      _plugin,
      id: id,
      title: title,
      body: body,
      at: tz.TZDateTime.from(at, _algiers!),
      details: _details(channelName, channelDescription),
      payload: payload,
      wantExact: true,
    );
  }

  @override
  Future<void> showNow(
    int id,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async {
    if (kNotifV2) return;
    if (!await _ready()) return;
    await _plugin.show(
      id,
      title,
      body,
      _details(channelName, channelDescription),
      payload: payload,
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (!await _ready()) return;
    await _plugin.cancel(id);
  }

  @override
  Future<bool> isShowing(int id) async {
    if (!await _ready()) return false;
    try {
      final active = await _plugin.getActiveNotifications();
      return active.any((n) => n.id == id);
    } catch (_) {
      return false;
    }
  }
}

/// FCM topics (a fake in tests).
abstract interface class NbTopics {
  Future<void> subscribe(String topic);
  Future<void> unsubscribe(String topic);
}

/// Decoded JSON of a public CDN file, null = not published (404).
/// Throws when offline.
typedef NbFetch = Future<Object?> Function(String path);

Future<Object?> cdnJson(String path) async {
  final r = await http
      .get(Uri.parse('$cdnBaseUrl$path'))
      .timeout(const Duration(seconds: 15));
  if (r.statusCode == 404 || r.statusCode == 403) return null;
  if (r.statusCode != 200) throw Exception('cdn ${r.statusCode}');
  return jsonDecode(utf8.decode(r.bodyBytes));
}

/// schedule.json + day files, kept on the phone (works offline; fetched
/// again after [maxAge]).
class NbFiles {
  NbFiles(
    this._prefs,
    this._fetch,
    this._now, {
    this.maxAge = const Duration(hours: 3),
  });

  static const cacheKey = 'nb_file_cache_v1';
  final SharedPreferences _prefs;
  final NbFetch _fetch;
  final DateTime Function() _now;
  final Duration maxAge;

  Map<String, dynamic> _cache() {
    try {
      final v = jsonDecode(_prefs.getString(cacheKey) ?? '{}');
      return v is Map ? v.cast<String, dynamic>() : {};
    } catch (_) {
      return {};
    }
  }

  /// ({known: has a copy (null file = not published), file}).
  Future<({bool known, Object? file})> get(String path) async {
    final cache = _cache();
    final hit = cache[path];
    final now = _now().millisecondsSinceEpoch;
    if (hit is Map &&
        hit['at'] is num &&
        now - (hit['at'] as num) < maxAge.inMilliseconds) {
      return (known: true, file: hit['body']);
    }
    try {
      final body = await _fetch(path);
      cache[path] = {'at': now, 'body': body};
      // keep the schedule + the 6 newest day files
      final days = cache.keys.where((k) => k != 'v1/nb/schedule.json').toList()
        ..sort();
      for (final k in days.take(days.length > 6 ? days.length - 6 : 0)) {
        cache.remove(k);
      }
      await _prefs.setString(cacheKey, jsonEncode(cache));
      return (known: true, file: body);
    } catch (_) {
      if (hit is Map) return (known: true, file: hit['body']);
      return (known: false, file: null);
    }
  }

  Future<NbScheduleInfo> schedule() async =>
      NbScheduleInfo.fromJson((await get('v1/nb/schedule.json')).file);

  /// The games of [day], null = unknown (never fetched, offline).
  Future<List<NbGame>?> day(String day) async {
    final r = await get('v1/nb/$day.json');
    return r.known ? NbGame.listFromDayFile(r.file) : null;
  }
}

/// The Night Battle notification (channel [nbChannelId], HIGH importance).
NotificationDetails nbNotificationDetails(String name, String description) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          nbChannelId,
          name,
          channelDescription: description,
          importance: Importance.high,
          priority: Priority.high,
          icon: reminderSmallIcon,
          largeIcon: const DrawableResourceAndroidBitmap(reminderLargeIcon),
          color: FPalette.legacyBlue,
          // the local 20:20 reminder and the FCM backup share the id: an
          // update never rings twice
          onlyAlertOnce: true,
          timeoutAfter: 40 * 60 * 1000,
        ),
      );
