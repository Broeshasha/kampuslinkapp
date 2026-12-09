import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:shared_preferences/shared_preferences.dart';

/// RAMADAN MODE (founder 5 Dec): app_config 'ramadan' (SQL 121), sent to the
/// phone in the catalog, so the dates change without a new app. The SAME
/// rule as SQL public._ramadan_cfg and tools/autopilot/day_sim.py
/// ramadan_cfg (canonical copy: tools/autopilot/data/ramadan.json).
///
/// In Ramadan: night quiet from `night_quiet_from` (23:30, not 22:00), the
/// Maghrib window is `maghrib_quiet_before` / `_after` (30 / 30: iftar),
/// Night Battle at `nb_start` (21:45), the Daily 5 slots ring later
/// (`daily5_slots`). School hours are unchanged. A broken value falls back
/// to the normal rule; `"enabled": false` switches it all off.

/// Phone cache of the last app_config 'ramadan' (the background isolates
/// have no catalog). Written by the exact reminders run.
const ramadanCacheKey = 'ramadan_cfg_v1';

/// The reminder slot times outside Ramadan (= app_config reminder_slots,
/// SQL 81 = lib/ui/fhemt/core/core_loop.dart reminderSlotTimes; a test
/// checks they agree).
const normalSlotTimes = {
  'after_school': '18:30',
  'after_dinner': '20:30',
  'late_evening': '21:30',
};

final _hmRe = RegExp(r'^[0-9]{1,2}:[0-9]{1,2}$');
final _dayRe = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');

/// 'HH:MM' -> minute of the day, else [fallback] (same as SQL _cfg_hm).
int hmOr(Object? s, int fallback) {
  if (s is! String || !_hmRe.hasMatch(s)) return fallback;
  final p = s.split(':');
  final h = int.parse(p[0]);
  final m = int.parse(p[1]);
  return h <= 23 && m <= 59 ? h * 60 + m : fallback;
}

int _minutesOr(Object? v, int fallback, int max) =>
    v is int && v >= 0 && v <= max ? v : fallback;

/// The Ramadan rules of one day (minutes of the day).
@immutable
class RamadanDay {
  const RamadanDay({
    required this.nightFrom,
    required this.maghribBefore,
    required this.maghribAfter,
    required this.nbStart,
    required this.nbReminderBefore,
    required this.slots,
    this.channelFrom,
    this.channelTo,
  });

  final int nightFrom, maghribBefore, maghribAfter, nbStart, nbReminderBefore;

  /// SQL 123 channel_window: channel bell pushes only between these minutes
  /// (22:00-23:15). Both null = no channel_window in the setting: the normal
  /// 13:05-21:59 window. A broken value = 22:00 / 23:15. SAME as SQL
  /// _ramadan_cfg and tools/autopilot/day_sim.py.
  final int? channelFrom, channelTo;

  /// slot id -> Ramadan minute ('after_school' -> 21:15).
  final Map<String, int> slots;

  /// A normal slot time ("18:30") -> its Ramadan minute, null = not a slot
  /// (a student's own time stays as it is).
  int? slotMinuteFor(String hhmm) {
    for (final e in normalSlotTimes.entries) {
      if (e.value == hhmm) return slots[e.key];
    }
    return null;
  }
}

@immutable
class RamadanConfig {
  const RamadanConfig(this.raw);

  /// The app_config value as sent (kept as is, read on demand).
  final Map<String, dynamic> raw;

  static RamadanConfig? fromJson(Object? j) =>
      j is Map ? RamadanConfig(j.cast<String, dynamic>()) : null;

  bool get enabled => raw['enabled'] != false;
  bool get estimated => raw['estimated'] == true;
  String get from => '${raw['from'] ?? ''}';
  String get to => '${raw['to'] ?? ''}';

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// The rules for [day] (Algiers wall date, only y/m/d read), null = not
  /// Ramadan (or switched off / unreadable).
  RamadanDay? on(DateTime day) {
    if (!enabled || !_dayRe.hasMatch(from) || !_dayRe.hasMatch(to)) {
      return null;
    }
    if (DateTime.tryParse(from) == null || DateTime.tryParse(to) == null) {
      return null;
    }
    final iso = _iso(day);
    if (iso.compareTo(from) < 0 || iso.compareTo(to) > 0) return null;
    final slots = <String, int>{};
    final s = raw['daily5_slots'];
    if (s is Map) {
      for (final e in s.entries) {
        final m = hmOr(e.value, -1);
        if (m >= 0) slots['${e.key}'] = m;
      }
    }
    int? cFrom, cTo;
    if (raw.containsKey('channel_window')) {
      final w = raw['channel_window'];
      cFrom = hmOr(w is Map ? w['from'] : null, 22 * 60);
      cTo = hmOr(w is Map ? w['to'] : null, 23 * 60 + 15);
      if (cFrom > cTo) (cFrom, cTo) = (22 * 60, 23 * 60 + 15);
    }
    return RamadanDay(
      channelFrom: cFrom,
      channelTo: cTo,
      nightFrom: hmOr(raw['night_quiet_from'], 22 * 60),
      maghribBefore: _minutesOr(raw['maghrib_quiet_before'], 30, 180),
      maghribAfter: _minutesOr(raw['maghrib_quiet_after'], 30, 180),
      nbStart: hmOr(raw['nb_start'], 20 * 60 + 30),
      nbReminderBefore: _minutesOr(raw['nb_reminder_minutes_before'], 10, 120),
      slots: slots,
    );
  }

  /// The cached setting (null = none / unreadable). Never throws.
  static RamadanConfig? read(SharedPreferences prefs) {
    try {
      final s = prefs.getString(ramadanCacheKey);
      return s == null ? null : fromJson(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  /// Keeps the catalog's value on the phone (null = the server has none:
  /// the cache is removed). Never throws.
  static Future<void> save(SharedPreferences prefs, Object? value) async {
    try {
      if (value is Map) {
        final s = jsonEncode(value);
        if (prefs.getString(ramadanCacheKey) != s) {
          await prefs.setString(ramadanCacheKey, s);
        }
      } else if (prefs.containsKey(ramadanCacheKey)) {
        await prefs.remove(ramadanCacheKey);
      }
    } catch (_) {}
  }
}

String _hm(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// What the student SEES for a reminder time on [now]'s day: a slot time
/// ("20:30") shows its Ramadan time ("22:15") on a Ramadan day; a student's
/// own time is shown as it is. The saved setting never changes (the plan
/// moves the slot the same way), so after Ramadan the normal time is back.
String shownReminderTime(String hhmm, SharedPreferences prefs, DateTime now) {
  final m = RamadanConfig.read(prefs)?.on(now)?.slotMinuteFor(hhmm);
  return m == null ? hhmm : _hm(m);
}

/// The three slot times as shown on [now]'s day (see [shownReminderTime]).
Map<String, String> shownSlotTimes(SharedPreferences prefs, DateTime now) => {
  for (final e in normalSlotTimes.entries)
    e.key: shownReminderTime(e.value, prefs, now),
};
