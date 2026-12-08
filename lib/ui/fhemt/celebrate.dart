import 'package:shared_preferences/shared_preferences.dart';

/// Prefs key: the day today's-plan confetti was last shown ("2026-12-08").
const planConfettiKey = 'p2_plan_confetti_day';

/// true once per calendar day for [key] (then false until tomorrow), and
/// remembers it. Celebrations stay special: never twice the same day, even
/// after a restart. Never throws (no prefs = no celebration).
bool takeOncePerDay(SharedPreferences prefs, String key, DateTime now) {
  try {
    final day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    if (prefs.getString(key) == day) return false;
    prefs.setString(key, day);
    return true;
  } catch (_) {
    return false;
  }
}
