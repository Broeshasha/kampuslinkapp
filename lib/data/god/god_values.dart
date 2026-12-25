/// FHEMT EAGLE EYE (founder only): the pure rules behind the dashboard, kept
/// apart from the widgets so they are unit-tested (test/god/).
/// Users are minors: the server only ever sends totals; a group of 1-9
/// students arrives as the text "<10" and is shown exactly like that.
library;

/// Algeria has no summer time: Algiers = UTC+1 all year.
DateTime algiersNow([DateTime? now]) => (now ?? DateTime.now()).toUtc().add(const Duration(hours: 1));

String _two(int n) => n.toString().padLeft(2, '0');

String isoDay(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

DateTime? parseDay(Object? v) {
  if (v is! String || v.length < 10) return null;
  final d = DateTime.tryParse(v.substring(0, 10));
  return d == null ? null : DateTime.utc(d.year, d.month, d.day);
}

/// Monday of the week of [d] (Play installs are typed per week).
DateTime mondayOf(DateTime d) {
  final day = DateTime.utc(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

// ------------------------------------------------------------------ numbers

/// A count as the server sent it: a number, "<10", or nothing.
/// Never turns "<10" into a number (no guessing a small group).
String countText(Object? v) {
  if (v == null) return '—';
  if (v is String) return v == '<10' ? '<10' : v;
  if (v is num) return _thousands(v.round());
  return '—';
}

String pctText(Object? v) {
  if (v is num) return '${v % 1 == 0 ? v.toInt() : v.toStringAsFixed(1)}%';
  return '—';
}

String _thousands(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

/// The number behind a count, or null for "<10" / missing (a chart draws a
/// faint stub for those, never a made-up height).
num? countValue(Object? v) => v is num ? v : null;

/// The server's trend (1 up, -1 down, 0 same, null = too few students).
enum Trend { up, down, same, none }

Trend trendOf(Object? v) => switch (v) {
  num n when n > 0 => Trend.up,
  num n when n < 0 => Trend.down,
  num _ => Trend.same,
  _ => Trend.none,
};

// ------------------------------------------------------------------ the daily rows

/// One saved day (god_daily row), newest first in [GodDays.days].
class GodDay {
  const GodDay(this.day, this.data, this.computedAt);

  final DateTime day;
  final Map<String, dynamic> data;
  final DateTime? computedAt;

  Object? operator [](String k) => data[k];

  Map<String, dynamic> get app => _map(data['app']);
  Map<String, dynamic> get snapshot => _map(data['snapshot']);
}

Map<String, dynamic> _map(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};
List<Map<String, dynamic>> _list(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) e.cast<String, dynamic>()] : const [];

class GodDays {
  const GodDays({this.days = const [], this.manual = const {}, this.audit = const [], this.today});

  factory GodDays.fromJson(Map<String, dynamic> j) {
    final days = <GodDay>[];
    for (final r in _list(j['days'])) {
      final d = parseDay(r['day']);
      if (d == null) continue;
      days.add(GodDay(d, _map(r['data']), DateTime.tryParse('${r['computed_at'] ?? ''}')));
    }
    days.sort((a, b) => b.day.compareTo(a.day));
    return GodDays(days: days, manual: _map(j['manual']), audit: _list(j['audit']), today: parseDay(j['today']));
  }

  final List<GodDay> days;
  final Map<String, dynamic> manual;
  final List<Map<String, dynamic>> audit;
  final DateTime? today;

  /// The newest day that has the lists (retention, top 10 ...).
  GodDay? get latestSnapshot {
    for (final d in days) {
      if (d.data['snapshot'] is Map) return d;
    }
    return null;
  }

  /// One value per day, oldest first, for the last [n] days that are saved.
  List<({DateTime day, Object? v})> series(Object? Function(GodDay d) pick, {int n = 30}) {
    final out = [for (final d in days.take(n)) (day: d.day, v: pick(d))];
    return out.reversed.toList();
  }

  /// Play installs the founder typed, newest week first.
  List<({DateTime week, int n})> get playInstalls {
    final out = <({DateTime week, int n})>[];
    manual.forEach((k, v) {
      if (!k.startsWith('play_installs:') || v is! num) return;
      final w = parseDay(k.substring(14));
      if (w != null) out.add((week: w, n: v.toInt()));
    });
    out.sort((a, b) => b.week.compareTo(a.week));
    return out;
  }
}

/// Sums a series of counts. Any "<10" day makes the total a lower bound
/// ("at least N"), shown with a "+".
String sumText(Iterable<Object?> values) {
  var s = 0;
  var small = 0;
  for (final v in values) {
    if (v is num) s += v.round();
    if (v == '<10') small++; // 1 to 9: counts as at least 1
  }
  return small > 0 ? '${_thousands(s + small)}+' : _thousands(s);
}

/// App build number -> the version name the founder knows.
String buildName(String build) => switch (int.tryParse(build)) {
  null => build,
  <= 13 => '1.4.0 ($build)',
  final b => '1.4.1+$b',
};

// ------------------------------------------------------------------ system health

enum Level { green, amber, red, grey }

Level worst(Iterable<Level> ls) {
  var w = Level.green;
  for (final l in ls) {
    if (l == Level.red) return Level.red;
    if (l == Level.amber) w = Level.amber;
  }
  return w;
}

class GodCheck {
  const GodCheck(this.key, this.name, this.level, this.value, this.todo);

  final String key;
  final String name;
  final Level level;
  final String value;

  /// What the founder does now (plain English). Empty when green.
  final String todo;
}

String ageText(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 48) return '${d.inHours} h ago';
  return '${d.inDays} days ago';
}

/// The facts read from the public CDN (no keys, no student data).
class CdnFacts {
  const CdnFacts({
    this.heartbeatAt,
    this.check,
    this.daily5Indexes = const {},
    this.nbIndex,
    this.telegram,
    this.videos,
    this.readOk = true,
  });

  final DateTime? heartbeatAt;
  final Map<String, dynamic>? check;
  final Map<String, Map<String, dynamic>?> daily5Indexes;
  final Object? nbIndex;
  final Map<String, dynamic>? telegram;
  final String? videos;

  /// false = nothing could be read (offline / blocked): checks show grey.
  final bool readOk;
}

/// The last day a CDN index has a file for ({days: {...}} or a list of days).
DateTime? lastIndexDay(Object? ix) {
  Iterable<Object?> keys = const [];
  if (ix is Map && ix['days'] is Map) keys = (ix['days'] as Map).keys;
  if (ix is Map && ix['days'] is List) keys = ix['days'] as List;
  if (ix is List) keys = ix;
  DateTime? best;
  for (final k in keys) {
    final d = parseDay(k is Map ? k['day'] : k);
    if (d != null && (best == null || d.isAfter(best))) best = d;
  }
  return best;
}

/// The Daily 5 horizon = the last day EVERY stream has a file (the earliest
/// of the per-stream last days), like kl-push autopilot.js horizonOf().
DateTime? daily5Horizon(Map<String, Map<String, dynamic>?> ix) {
  if (ix.isEmpty) return null;
  DateTime? min;
  for (final v in ix.values) {
    final d = lastIndexDay(v);
    if (d == null) return null;
    if (min == null || d.isBefore(min)) min = d;
  }
  return min;
}

const _mb = 1024 * 1024;

/// Every health check, green / amber / red / grey, with "what to do".
/// [sys] = god_system() (database facts), [cdn] = public files. [now] = UTC.
List<GodCheck> systemChecks(Map<String, dynamic> sys, CdnFacts cdn, DateTime now) {
  final out = <GodCheck>[];
  final local = algiersNow(now);
  final today = DateTime.utc(local.year, local.month, local.day);
  final minute = local.hour * 60 + local.minute;

  // 1 kl-push heartbeat (written once an hour)
  if (!cdn.readOk) {
    out.add(const GodCheck('heartbeat', 'kl-push heartbeat', Level.grey, 'could not read the CDN',
        'You are offline (or the CDN is blocked). Try again later.'));
  } else if (cdn.heartbeatAt == null) {
    out.add(const GodCheck('heartbeat', 'kl-push heartbeat', Level.amber, 'no heartbeat file',
        'The kl-push version with the heartbeat may not be deployed. Ask Claude; students are not affected.'));
  } else {
    final age = now.difference(cdn.heartbeatAt!);
    final l = age.inMinutes < 90 ? Level.green : (age.inHours < 3 ? Level.amber : Level.red);
    out.add(GodCheck('heartbeat', 'kl-push heartbeat', l, ageText(age),
        l == Level.green ? '' : l == Level.amber
            ? 'kl-push missed its last hour. Look again in 1 hour.'
            : 'kl-push looks stopped: no pushes, no autopilot. Cloudflare > Workers > kl-push > Logs, then tell Claude.'));
  }

  // 2 brain nightly (last run + undo)
  final mode = '${sys['brain_mode'] ?? 'off'}'.replaceAll('"', '');
  final ran = DateTime.tryParse('${sys['brain_last_run'] ?? ''}');
  if (mode == 'off') {
    out.add(const GodCheck('brain', 'Brain nightly', Level.grey, 'brain is off', ''));
  } else if (ran == null) {
    out.add(const GodCheck('brain', 'Brain nightly', Level.amber, 'never ran',
        'The 02:10 job has not saved a run yet (dry runs save nothing). Fine before BRAIN_NIGHTLY_LIVE; else tell Claude.'));
  } else {
    final age = now.difference(ran);
    final undo = sys['brain_undo'] is num && (sys['brain_undo'] as num) > 0;
    final l = undo ? Level.amber : (age.inHours < 30 ? Level.green : (age.inHours < 54 ? Level.amber : Level.red));
    out.add(GodCheck('brain', 'Brain nightly', l, '${ageText(age)}${undo ? ' · undo ON' : ''}',
        undo ? 'The nightly undid itself (a model got worse). Students get the safe rules. Tell Claude in the morning.'
            : l == Level.green ? '' : 'The nightly did not run last night. GitHub > Actions > Brain nightly. Students are not affected.'));
  }

  // 3 autopilot 09:00 check (check.json)
  if (cdn.readOk) {
    final c = cdn.check;
    final cday = parseDay(c?['day']);
    final ok = c?['ok'] == true && cday == today;
    final Level l;
    if (ok) {
      l = Level.green;
    } else if (cday == null || cday.isBefore(today.subtract(const Duration(days: 1)))) {
      l = Level.red; // no check for 2 days
    } else if (minute < 13 * 60) {
      l = Level.green; // today's check may still be running (retries until 13:00)
    } else {
      l = Level.amber;
    }
    out.add(GodCheck('autopilot', 'Autopilot daily check', l,
        c == null ? 'no check file' : '${c['day'] ?? '?'} ${c['ok'] == true ? 'OK' : 'NOT OK'}',
        l == Level.green ? '' : 'The 09:00 check of the coming days did not pass. It retries by itself; backup content is used. '
            'If red 2 days in a row: GitHub > Actions > Autopilot check, tell Claude.'));
  }

  // 4 Telegram jobs (poll 13:00, card 20:00, solution 21:30)
  if (cdn.readOk) {
    final t = cdn.telegram;
    final d = t?['days'] is Map ? (t!['days'] as Map)[isoDay(today)] : null;
    final m = d is Map ? d : const {};
    final missing = <String>[
      if (minute >= 14 * 60 && m['poll'] != true) 'poll',
      if (minute >= 21 * 60 && m['card'] != true && m['session'] != true) 'card',
      if (minute >= 22 * 60 && m['poll'] == true && m['solution'] != true) 'solution',
    ];
    final l = t == null ? Level.grey : (missing.isEmpty ? Level.green : Level.amber);
    out.add(GodCheck('telegram', 'Telegram jobs', l,
        t == null ? 'state file not readable' : missing.isEmpty ? 'on time today' : 'missing today: ${missing.join(', ')}',
        l == Level.amber ? 'A Telegram post was missed today. They retry by themselves; tomorrow runs normally. Nothing to do.' : ''));
  }

  // 5 Night Battle job (days prepared ahead) + last game
  if (cdn.readOk) {
    final h = lastIndexDay(cdn.nbIndex);
    final ahead = h?.difference(today).inDays;
    final l = ahead == null ? Level.amber : (ahead >= 7 ? Level.green : (ahead >= 1 ? Level.amber : Level.red));
    final last = DateTime.tryParse('${sys['nb_last_game'] ?? ''}');
    out.add(GodCheck('nb', 'Night Battle job', l,
        '${ahead == null ? 'no schedule file' : '$ahead days ready'}${last == null ? '' : ' · last game ${ageText(now.difference(last))}'}',
        l == Level.green ? '' : 'Night Battle nights are almost not prepared. The weekly prepare job restarts by itself; '
            'if still here tomorrow: GitHub > Actions > Night Battle, tell Claude.'));
  }

  // 6 Daily 5 horizon (days ready)
  if (cdn.readOk) {
    final h = daily5Horizon(cdn.daily5Indexes);
    final ahead = h?.difference(today).inDays;
    final l = ahead == null ? Level.red : (ahead >= 30 ? Level.green : (ahead >= 7 ? Level.amber : Level.red));
    out.add(GodCheck('daily5', 'Daily 5 days ready', l, ahead == null ? 'unknown' : '$ahead days (until ${isoDay(h!)})',
        l == Level.green ? '' : 'Daily 5 is prepared only $ahead days ahead (should be 60). kl-push restarts the prepare job every hour; '
            'if still here tomorrow, tell Claude.'));
  }

  // 7 database size vs the 500 MB free plan
  final bytes = sys['db_bytes'];
  if (bytes is num) {
    final mb = bytes / _mb;
    final l = mb < 350 ? Level.green : (mb < 450 ? Level.amber : Level.red);
    out.add(GodCheck('db', 'Database size', l, '${mb.toStringAsFixed(0)} MB of 500 MB',
        l == Level.green ? '' : 'The database is getting full. Tell Claude (old logs can be cleaned; never delete lessons).'));
  }

  // 8 notifications sent / failed today
  final nt = sys['notif_today'];
  if (nt is Map) {
    final sent = (nt['sent'] as num?) ?? 0;
    final failed = (nt['failed'] as num?) ?? 0;
    final rate = sent + failed == 0 ? 0 : failed / (sent + failed);
    final l = rate > 0.2 ? Level.red : (rate > 0.05 ? Level.amber : Level.green);
    out.add(GodCheck('notif', 'Notifications today', l, 'sent ${sent.toInt()} · failed ${failed.toInt()}',
        l == Level.green ? '' : 'Many pushes failed today. If red: use the notif_v2 switch below to go back (off), then tell Claude.'));
  }

  // 9 this dashboard's own daily job
  final gd = parseDay(sys['god_last_day']);
  out.add(GodCheck('god', 'Dashboard daily job', gd == null ? Level.amber
      : (gd.isBefore(today.subtract(const Duration(days: 1))) ? Level.amber : Level.green),
      gd == null ? 'no day saved yet' : 'last day ${isoDay(gd)}',
      gd == null || gd.isBefore(today.subtract(const Duration(days: 1)))
          ? 'Press "Compute now" at the top of Growth. The 02:50 job starts after the next merge to main.' : ''));

  // 10 unfixed alerts today
  final alerts = sys['alerts'];
  if (alerts is List) {
    final open = alerts.whereType<Map>().where((a) => parseDay(a['day']) == today && a['fixed'] != true).length;
    out.add(GodCheck('alerts', 'Telegram alerts today', open == 0 ? Level.green : Level.amber,
        open == 0 ? 'none open' : '$open open', open == 0 ? '' : 'Read them below. Each one says if you must act.'));
  }

  // 11-12 not readable from the app (honest grey)
  out.add(const GodCheck('r2', 'R2 storage size', Level.grey, 'not readable here',
      'Cloudflare > R2 > Overview shows the size (10 GB free).'));
  out.add(const GodCheck('modal', 'Modal spend', Level.grey, 'not readable here',
      'modal.com > Usage shows the month\'s spend.'));
  return out;
}

// ------------------------------------------------------------------ switches

/// The switches that need the founder to type YES (the server checks too).
const dangerSwitches = {'content_v2_percent', 'brain_mode', 'notif_v2_mode'};

/// Only these keys are shown as settable (the server whitelist is the same).
const knownSwitches = [
  'content_v2_percent', 'brain_mode', 'home_ranker', 'notif_planner', 'stage4_models', 'notif_v2_mode', 'play_rollout',
];

bool yesTyped(String typed) => typed.trim() == 'YES';

/// Can the "Change" button be pressed?
bool canConfirmSwitch({required bool danger, required String typed, required Object? from, required Object? to}) {
  if (to == null || '$to' == '$from') return false;
  return !danger || yesTyped(typed);
}

String switchValueText(Object? v) {
  if (v == null) return 'not set';
  if (v is Map) return v.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  return '$v';
}

class SwitchText {
  const SwitchText(this.title, this.happens, this.back);

  final String title;

  /// What will happen when the switch gets the value.
  final String Function(Object? value) happens;

  /// The way back, in one or two sentences.
  final String back;
}

final Map<String, SwitchText> switchTexts = {
  'content_v2_percent': SwitchText(
    'Content V2 for all students (%)',
    (v) => v == 0
        ? 'Only the test accounts get the new V2 lessons. Everybody else reads V1. 1.4.0 phones never see V2.'
        : '$v% of students on the new app get the new V2 lessons at their next app start. 1.4.0 phones never see V2.',
    'Set it back to 0: those students read V1 again at the next start. Their progress is kept.',
  ),
  'brain_mode': SwitchText(
    'Brain (study plan)',
    (v) => switch (v) {
      'off' => 'Nobody gets the brain plan. Reviews go back to the old boxes (Leitner).',
      'testers' => 'Only the test accounts get the brain plan.',
      _ => 'Every student on the new app gets the brain plan, the new reviews (FSRS) and the placement offer.',
    },
    'Set it back to "testers" or "off". Phones read the switch once a day, so the change reaches everybody within a day. Saved brain data stays.',
  ),
  'home_ranker': SwitchText(
    'Brain order on Home',
    (v) => v == 'on' ? 'Brain students see the Home cards in the brain\'s order.' : 'Home uses the normal order.',
    'Set it back to "off". Phones follow within a day.',
  ),
  'notif_planner': SwitchText(
    'Push times planner',
    (v) => switch (v) {
      'brain_v1' => 'kl-push uses the brain\'s hints to pick push times (brain students only).',
      'shadow' => 'kl-push sends with the normal rules and only logs what the brain would have done.',
      _ => 'kl-push uses the normal rules (rules_v1), with no brain log.',
    },
    'Set it back to "shadow" (the value now on production). It acts on the next kl-push run (5 minutes).',
  ),
  'stage4_models': SwitchText(
    'Nightly models',
    (_) => 'All 4 nightly models go back to "shadow": they compute but change nothing for students. '
        '"auto" is for the advisor only and cannot be set here.',
    'Nothing to undo: shadow is the safe value.',
  ),
  'notif_v2_mode': SwitchText(
    'Notifications V2',
    (v) => v == 'on'
        ? 'kl-push sends the new V2 notifications. The old Night Battle server reminder is turned off (same as SQL 157).'
        : 'EMERGENCY OFF: V2 stops within 5 minutes, the old push system sends again and the old Night Battle reminder is back on (same as 157_ROLLBACK).',
    'Choose the other value. It acts on the next kl-push run (5 minutes).',
  ),
  'play_rollout': SwitchText(
    'Play rollout % (your note)',
    (v) => 'Only a note on this dashboard: you write $v% because Play Console shows it. Nothing changes for students.',
    'Change the note.',
  ),
};
