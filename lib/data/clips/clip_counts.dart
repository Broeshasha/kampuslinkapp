import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/logger.dart';
import '../reminders/exact_plan.dart' show algiersDayKey;

/// Lesson clips: how often each clip was shown, played, replayed, how often
/// the lesson was finished after it, and the first answers to that section's
/// questions after it. TOTALS PER CLIP ONLY: no student id, no time, no
/// lesson. Kept on the phone and sent once a day (lesson_clip_counts);
/// cleared only after the server said ok. Never throws: a counter must
/// never break a lesson.
class ClipCounts {
  ClipCounts(this._prefs, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferences _prefs;
  final DateTime Function() _now;

  static const _totalsKey = 'clip_counts_v1';

  /// Which clips were shown in which lesson (phone only, never sent).
  static const _seenKey = 'clip_seen_v1';
  static const _sentDayKey = 'clip_counts_sent_day';
  static const _tryKey = 'clip_counts_try_at';
  static const maxRows = 100; // the server refuses more (SQL 221)
  static const _maxLessons = 80;
  static const fields = ['shown', 'played', 'replayed', 'finished', 'q_total', 'q_right'];

  Map<String, dynamic> _read(String key) {
    try {
      final v = jsonDecode(_prefs.getString(key) ?? '{}');
      return v is Map ? v.cast<String, dynamic>() : {};
    } catch (_) {
      return {};
    }
  }

  static Map<String, dynamic> _map(Object? v) => v is Map ? v.cast<String, dynamic>() : {};
  static int _int(Object? v) => v is num ? v.toInt() : 0;

  /// clip id -> its totals not sent yet.
  Map<String, Map<String, int>> get totals => {
    for (final e in _read(_totalsKey).entries)
      e.key: {for (final f in fields) f: _int(_map(e.value)[f])},
  };

  void _write(String key, Object value) {
    _prefs.setString(key, jsonEncode(value)).ignore();
  }

  void _bump(String clip, String field) {
    final t = totals;
    final c = t.putIfAbsent(clip, () => {});
    c[field] = _int(c[field]) + 1;
    _write(_totalsKey, t);
  }

  /// On screen for the first time in this opening of the lesson.
  void shown(int lessonId, String clip, Set<String> qRefs) {
    _bump(clip, 'shown');
    final seen = _read(_seenKey);
    final lesson = _map(seen.remove('$lessonId'));
    final before = _map(lesson[clip]);
    lesson[clip] = {
      'r': qRefs.toList(),
      if (before['a'] is List) 'a': before['a'],
    };
    seen['$lessonId'] = lesson; // newest last
    while (seen.length > _maxLessons) {
      seen.remove(seen.keys.first);
    }
    _write(_seenKey, seen);
  }

  void played(String clip) => _bump(clip, 'played');
  void replayed(String clip) => _bump(clip, 'replayed');

  /// The lesson was finished: once for each clip shown since the last time.
  void finished(int lessonId) {
    if (!_prefs.containsKey(_seenKey)) return; // no clip ever shown here
    final seen = _read(_seenKey);
    final lesson = _map(seen['$lessonId']);
    var changed = false;
    for (final e in lesson.entries) {
      final m = _map(e.value);
      if (m['f'] == true) continue;
      m['f'] = true;
      lesson[e.key] = m;
      changed = true;
      _bump(e.key, 'finished');
    }
    if (!changed) return;
    seen['$lessonId'] = lesson;
    _write(_seenKey, seen);
  }

  /// A quiz answer: counts when a clip of this question's section was shown
  /// before, and only the first answer to it.
  void answered(int lessonId, String? ref, {required bool right}) {
    if (ref == null || ref.isEmpty || !_prefs.containsKey(_seenKey)) return;
    final seen = _read(_seenKey);
    final lesson = _map(seen['$lessonId']);
    var changed = false;
    for (final e in lesson.entries) {
      final m = _map(e.value);
      final refs = m['r'], done = [...(m['a'] is List ? m['a'] as List : const [])];
      if (refs is! List || !refs.contains(ref) || done.contains(ref)) continue;
      m['a'] = [...done, ref];
      lesson[e.key] = m;
      changed = true;
      _bump(e.key, 'q_total');
      if (right) _bump(e.key, 'q_right');
    }
    if (!changed) return;
    seen['$lessonId'] = lesson;
    _write(_seenKey, seen);
  }

  /// true = a lesson clip of this lesson was shown (cheap check first).
  bool hasSeen(int lessonId) =>
      _prefs.containsKey(_seenKey) && _read(_seenKey).containsKey('$lessonId');

  /// At most once a day; after a "no" (offline, function not there yet) not
  /// again for 6 hours. What was counted meanwhile stays.
  Future<bool> maybeSend(
    Future<Object?> Function(String name, Map<String, dynamic> params) rpc,
    int? build,
  ) async {
    if (build == null || build < 1 || !_prefs.containsKey(_totalsKey)) return false;
    final now = _now();
    final day = algiersDayKey(now);
    if (_prefs.getString(_sentDayKey) == day) return false;
    final tried = _prefs.getInt(_tryKey);
    final ago = tried == null ? null : now.millisecondsSinceEpoch - tried;
    if (ago != null && ago >= 0 && ago < const Duration(hours: 6).inMilliseconds) return false;
    final sent = {
      for (final e in totals.entries.where((e) => e.value.values.any((n) => n > 0)).take(maxRows)) e.key: e.value,
    };
    if (sent.isEmpty) return false;
    try {
      await _prefs.setInt(_tryKey, now.millisecondsSinceEpoch);
      final r = await rpc('lesson_clip_counts', {
        'p_build': build,
        'p_rows': [for (final e in sent.entries) {'clip': e.key, ...e.value}],
      });
      if (r is! Map || r['ok'] != true) return false;
      final left = totals;
      for (final e in sent.entries) {
        final c = left[e.key];
        if (c == null) continue;
        for (final f in fields) {
          c[f] = (_int(c[f]) - _int(e.value[f])).clamp(0, 1 << 30);
        }
        if (c.values.every((n) => n == 0)) left.remove(e.key);
      }
      if (left.isEmpty) {
        await _prefs.remove(_totalsKey);
      } else {
        await _prefs.setString(_totalsKey, jsonEncode(left));
      }
      await _prefs.setString(_sentDayKey, day);
      await _prefs.remove(_tryKey);
      return true;
    } catch (e) {
      appLog.info('clip counts: ${e.runtimeType}'); // offline, or not on the server yet
      return false;
    }
  }
}
