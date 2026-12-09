import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// Stars of one level (0-3) on this phone.
class LevelRecord {
  const LevelRecord({this.stars = 0, this.best = 0, this.firstDay, this.plays = 0});

  final int stars;

  /// Best share of right answers, 0-100.
  final int best;

  /// Day ("2026-12-09") the level first got a star: the 3rd star needs
  /// another day (anti-cramming E).
  final String? firstDay;
  final int plays;

  static LevelRecord fromJson(Object? v) {
    if (v is! Map) return const LevelRecord();
    int i(Object? x) => x is num ? x.toInt() : 0;
    return LevelRecord(
      stars: i(v['s']).clamp(0, 3),
      best: i(v['b']),
      firstDay: v['d'] is String ? v['d'] as String : null,
      plays: i(v['p']),
    );
  }

  Map<String, Object?> toJson() => {'s': stars, 'b': best, 'd': ?firstDay, 'p': plays};
}

/// 1 star from 50% right, 2 from 70%, 3 from 90%.
int starsFor(int right, int total) {
  if (total <= 0) return 0;
  final share = right / total;
  if (share >= 0.9) return 3;
  if (share >= 0.7) return 2;
  if (share >= 0.5) return 1;
  return 0;
}

/// After a game: the level's new record. A 3rd star earned on the day the
/// level got its first star waits (2 stars now, "come back another day").
({LevelRecord record, bool thirdStarWaits, int gained}) applyGame(
  LevelRecord old, {
  required int earned,
  required int sharePct,
  required String today,
}) {
  final firstDay = old.firstDay ?? (earned > 0 ? today : null);
  var stars = math.max(old.stars, earned);
  var waits = false;
  if (stars == 3 && old.stars < 3 && (firstDay == null || firstDay == today)) {
    stars = 2;
    waits = true;
  }
  stars = math.max(stars, old.stars);
  return (
    record: LevelRecord(
      stars: stars,
      best: math.max(old.best, sharePct),
      firstDay: firstDay,
      plays: old.plays + 1,
    ),
    thirdStarWaits: waits,
    gained: stars - old.stars,
  );
}

/// The last level played (Home "Continue" card).
class LastPlayed {
  const LastPlayed({
    required this.moduleId,
    required this.chapterRef,
    required this.level,
    required this.worldNumber,
    required this.worldTitle,
    required this.subject,
  });

  final int moduleId;
  final String chapterRef;
  final int level, worldNumber;
  final String worldTitle;

  /// FSubject name ("physics").
  final String subject;

  static LastPlayed? fromJson(Object? v) {
    if (v is! Map) return null;
    final m = v['m'], c = v['c'], l = v['l'];
    if (m is! int || c is! String || l is! int) return null;
    return LastPlayed(
      moduleId: m,
      chapterRef: c,
      level: l,
      worldNumber: v['n'] is int ? v['n'] as int : 1,
      worldTitle: '${v['t'] ?? ''}',
      subject: '${v['s'] ?? 'general'}',
    );
  }

  Map<String, Object?> toJson() => {
    'm': moduleId,
    'c': chapterRef,
    'l': level,
    'n': worldNumber,
    't': worldTitle,
    's': subject,
  };
}

/// Game progress on the phone only (no server table; Keep Supabase
/// light): stars per level, questions already seen, last level played, the
/// student's recent accuracy for the bot suggestion, two settings.
class GameProgress {
  GameProgress(this._p, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferences _p;
  final DateTime Function() _now;

  static const _prefix = 'games_v1';
  static const quietBotKey = 'games_quiet_bot';

  /// «No timer»: also readable by the Daily 5 screen.
  static const noTimerKey = 'games_no_timer';

  String get today {
    final d = _now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// A random seed made once per phone: the same student keeps the same
  /// levels (deterministic), two students get different draws.
  int get seed {
    final s = _p.getInt('$_prefix:seed');
    if (s != null) return s;
    final made = math.Random().nextInt(1 << 31);
    _p.setInt('$_prefix:seed', made);
    return made;
  }

  Map<String, dynamic> _read(String key) {
    final raw = _p.getString(key);
    if (raw == null) return {};
    try {
      final v = jsonDecode(raw);
      return v is Map ? v.cast<String, dynamic>() : {};
    } on FormatException {
      return {};
    }
  }

  String _levelsKey(int moduleId) => '$_prefix:levels:$moduleId';
  String _seenKey(int moduleId) => '$_prefix:seen:$moduleId';

  LevelRecord level(int moduleId, String chapterRef, int n) =>
      LevelRecord.fromJson(_read(_levelsKey(moduleId))['$chapterRef:$n']);

  Map<int, LevelRecord> world(int moduleId, String chapterRef) {
    final all = _read(_levelsKey(moduleId));
    return {
      for (var n = 1; n <= 10; n++) n: LevelRecord.fromJson(all['$chapterRef:$n']),
    };
  }

  Set<String> seen(int moduleId) {
    final raw = _p.getStringList(_seenKey(moduleId));
    return raw == null ? <String>{} : raw.toSet();
  }

  int attempts(int moduleId, String chapterRef, int n) => level(moduleId, chapterRef, n).plays;

  /// Question ids of the last game of one level ([key] = "chapter:level"
  /// or "ep:LESSON_ID"), in the order played. Saved when the game STARTS,
  /// so leaving in the middle also counts: the next play draws others.
  List<String> lastSet(int moduleId, String key) =>
      _p.getStringList('$_prefix:last_set:$moduleId:$key') ?? const [];
  Future<void> setLastSet(int moduleId, String key, List<String> ids) =>
      _p.setStringList('$_prefix:last_set:$moduleId:$key', ids);

  LastPlayed? get last => LastPlayed.fromJson(_read('$_prefix:last'));

  /// Recent share of right answers (0..1; 0.6 before any game).
  double get accuracy => (_read('$_prefix:skill')['a'] as num?)?.toDouble() ?? 0.6;

  List<bool> get recentWins => [
    for (final w in (_read('$_prefix:skill')['w'] as List? ?? const [])) w == true,
  ];

  bool get quietBot => _p.getBool(quietBotKey) ?? false;
  Future<void> setQuietBot(bool v) => _p.setBool(quietBotKey, v);
  bool get noTimer => _p.getBool(noTimerKey) ?? false;
  Future<void> setNoTimer(bool v) => _p.setBool(noTimerKey, v);

  /// Saves a finished game. Returns the level's new record and whether a
  /// 3rd star waits for another day.
  Future<({LevelRecord record, bool thirdStarWaits, int gained})> saveGame({
    required int moduleId,
    required String chapterRef,
    required int level,
    required int right,
    required int total,
    required Iterable<String> seenIds,
    required LastPlayed last,
    bool? won,
    bool countsForStars = true,
  }) async {
    final levels = _read(_levelsKey(moduleId));
    final old = LevelRecord.fromJson(levels['$chapterRef:$level']);
    final earned = countsForStars ? starsFor(right, total) : 0;
    final share = total == 0 ? 0 : (right * 100 / total).round();
    final out = applyGame(old, earned: earned, sharePct: share, today: today);
    levels['$chapterRef:$level'] = out.record.toJson();
    await _p.setString(_levelsKey(moduleId), jsonEncode(levels));
    final seenNow = seen(moduleId)..addAll(seenIds);
    await _p.setStringList(_seenKey(moduleId), seenNow.toList());
    await _p.setString('$_prefix:last', jsonEncode(last.toJson()));
    final skill = _read('$_prefix:skill');
    final a = (skill['a'] as num?)?.toDouble() ?? 0.6;
    final wins = [...recentWins, ?won];
    await _p.setString(
      '$_prefix:skill',
      jsonEncode({
        'a': total == 0 ? a : a * 0.7 + (right / total) * 0.3,
        'w': wins.length > 10 ? wins.sublist(wins.length - 10) : wins,
      }),
    );
    return out;
  }
}
