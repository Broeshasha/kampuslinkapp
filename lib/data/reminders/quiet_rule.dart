import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The two school-year files, bundled as app assets (pubspec.yaml points at
/// the autopilot's own copies, so there is ONE source of truth).
const quietCalendarAsset = 'tools/autopilot/data/calendar_2026_27.json';
const quietMaghribAsset = 'tools/autopilot/data/maghrib_algiers_2026_27.json';

/// When the phone must stay silent: the SAME rule as the server
/// (SQL public._push_quiet_reason) and tools/autopilot/day_sim.py
/// `quiet_reason` / `next_allowed`. test/data/quiet_rule_test.dart checks
/// it against ~2,700 cases dumped from the Python code
/// (tools/autopilot/dump_quiet_cases.py).
///
///  - night: before 07:00 or from 22:00
///  - school: Sun, Mon, Wed, Thu 08:00-16:59, Tue 08:00-11:59, unless the
///    day is a holiday / public holiday of the calendar (Fri + Sat free)
///  - maghrib: from 30 min before to 30 min after Maghrib (Algiers)
///
/// Days are Algiers wall dates (only year / month / day are read).
class QuietRule {
  QuietRule({
    required List<({String from, String to})> holidays,
    required Set<String> publicHolidays,
    required Map<String, int> maghrib,
  }) : _holidays = holidays,
       _publicHolidays = publicHolidays,
       _maghrib = maghrib;

  factory QuietRule.fromJson(
    Map<String, dynamic> calendar,
    Map<String, dynamic> maghrib,
  ) {
    final holidays = <({String from, String to})>[];
    for (final p in (calendar['periods'] as List?) ?? const []) {
      if (p is Map && p['kind'] == 'holiday') {
        holidays.add((from: '${p['from']}', to: '${p['to']}'));
      }
    }
    final publicHolidays = <String>{
      for (final d in (calendar['days'] as List?) ?? const [])
        if (d is Map && d['kind'] == 'public_holiday') '${d['date']}',
    };
    final times = <String, int>{};
    final days = maghrib['days'];
    if (days is Map) {
      for (final e in days.entries) {
        final m = _hm('${e.value}');
        if (m != null) times['${e.key}'] = m;
      }
    }
    return QuietRule(
      holidays: holidays,
      publicHolidays: publicHolidays,
      maghrib: times,
    );
  }

  /// The files could not be read: night + school hours by weekday only
  /// (no holidays, no Maghrib window).
  factory QuietRule.nightOnly() => QuietRule(
    holidays: const [],
    publicHolidays: const {},
    maghrib: const {},
  );

  final List<({String from, String to})> _holidays;
  final Set<String> _publicHolidays;
  final Map<String, int> _maghrib;

  static QuietRule? _cached;

  /// The bundled files, read once per isolate. Never throws (night rule
  /// only if the files cannot be read).
  static Future<QuietRule> load([AssetBundle? bundle]) async {
    final hit = _cached;
    if (hit != null) return hit;
    try {
      final b = bundle ?? rootBundle;
      final cal = jsonDecode(await b.loadString(quietCalendarAsset));
      final mag = jsonDecode(await b.loadString(quietMaghribAsset));
      return _cached = QuietRule.fromJson(
        (cal as Map).cast<String, dynamic>(),
        (mag as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return QuietRule.nightOnly();
    }
  }

  static int? _hm(String s) {
    final p = s.split(':');
    if (p.length < 2) return null;
    final h = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    return h == null || m == null ? null : h * 60 + m;
  }

  static String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Holiday / public holiday (no school), like day_sim.free_day.
  bool freeDay(DateTime day) {
    final iso = isoDay(day);
    for (final h in _holidays) {
      if (h.from.compareTo(iso) <= 0 && iso.compareTo(h.to) <= 0) return true;
    }
    return _publicHolidays.contains(iso);
  }

  /// Maghrib minute of the day (Algiers), null = not in the file.
  int? maghrib(DateTime day) => _maghrib[isoDay(day)];

  /// 'night' / 'school' / 'maghrib', or null = a notification may ring.
  String? reason(DateTime day, int minute) {
    if (minute < 7 * 60 || minute >= 22 * 60) return 'night';
    // DateTime.weekday: Mon 1 .. Sun 7. School: Sun, Mon, Tue, Wed, Thu.
    final wd = DateTime.utc(day.year, day.month, day.day).weekday;
    if (wd != DateTime.friday && wd != DateTime.saturday && !freeDay(day)) {
      final end = wd == DateTime.tuesday ? 12 * 60 : 17 * 60;
      if (minute >= 8 * 60 && minute < end) return 'school';
    }
    final m = maghrib(day);
    if (m != null && m - 30 <= minute && minute < m + 30) return 'maghrib';
    return null;
  }

  /// The first allowed minute from [minute] the same evening (before
  /// 22:00), null = none (skip). Same as day_sim.next_allowed.
  int? nextAllowed(DateTime day, int minute) {
    for (var t = minute; t < 22 * 60; t++) {
      if (reason(day, t) == null) return t;
    }
    return null;
  }
}
