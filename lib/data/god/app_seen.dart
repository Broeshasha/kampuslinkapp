import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'god_values.dart' show algiersNow, isoDay;

/// The new app's once-a-day report for the founder's dashboard (SQL 184
/// app_seen): the app build + TODAY's small counters. Totals only reach the
/// founder ("<10" for small groups); the server keeps a row 60 days.
/// Counters are whole numbers per Algiers day; a resend sends the day's
/// totals again (the server keeps the larger value, never double counts).
abstract final class AppSeen {
  static const keys = {
    'plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels', 'challenge_sent', 'challenge_played',
    'home_first', // the first card of Home was tapped (+22)
  };
  static const _counts = 'app_seen_counts_v1';
  static const _sent = 'app_seen_sent_v1';

  /// Test seam: the clock.
  static DateTime Function() clock = DateTime.now;

  static String _day() => isoDay(algiersNow(clock()));

  static Map<String, int> _read(SharedPreferences p) {
    try {
      final j = jsonDecode(p.getString(_counts) ?? '{}') as Map<String, dynamic>;
      if (j['day'] != _day()) return {};
      return {for (final e in (j['c'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  /// +[by] on today's counter [key]. Never throws (a counter must never
  /// break a lesson, a plan or a card).
  static Future<void> bump(String key, [int by = 1]) async {
    if (!keys.contains(key) || by <= 0) return;
    try {
      final p = await SharedPreferences.getInstance();
      final c = _read(p);
      c[key] = ((c[key] ?? 0) + by).clamp(0, 999);
      await p.setString(_counts, jsonEncode({'day': _day(), 'c': c}));
    } catch (_) {}
  }

  static Map<String, int> todayCounts(SharedPreferences p) => _read(p);

  /// Due = nothing sent today yet, or a counter changed and the last send
  /// is 30+ minutes old.
  static bool due(SharedPreferences p) {
    try {
      final j = jsonDecode(p.getString(_sent) ?? '{}') as Map<String, dynamic>;
      if (j['day'] != _day()) return true;
      final at = DateTime.tryParse('${j['at']}');
      final same = jsonEncode(j['c']) == jsonEncode(_read(p));
      return !same && (at == null || clock().difference(at) >= const Duration(minutes: 30));
    } catch (_) {
      return true;
    }
  }

  /// Sends when [due]. [rpc] = the Supabase RPC call. Errors are swallowed
  /// (an old server without SQL 184 simply says no; next start tries again).
  static Future<bool> maybeSend(
    SharedPreferences p,
    Future<Object?> Function(String name, Map<String, dynamic> params) rpc,
    int? build,
  ) async {
    if (build == null || build < 1 || !due(p)) return false;
    final c = _read(p);
    try {
      final r = await rpc('app_seen', {'p_build': build, 'p_flags': c});
      if (r is Map && r['ok'] == true) {
        await p.setString(_sent, jsonEncode({'day': _day(), 'at': clock().toIso8601String(), 'c': c}));
        return true;
      }
    } catch (_) {}
    return false;
  }
}
