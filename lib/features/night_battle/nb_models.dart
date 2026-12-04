import '../../ui/fhemt/models.dart' show asMap, asMaps;

/// Night Battle data as the CDN day file (tools/nb/build_nb.py) and kl-live
/// (backend/workers/kl-live) send it. No questions before the game: those
/// come only through the WebSocket, the report and the replay.

int _int(Object? v, [int or = 0]) => v is int ? v : v is num ? v.toInt() : or;

DateTime? _ms(Object? v) =>
    v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true) : null;

/// Algiers time (UTC+1, no summer time) of a UTC instant, as a UTC DateTime
/// whose fields read as the Algiers clock.
DateTime algiers(DateTime t) => t.toUtc().add(const Duration(hours: 1));

/// "YYYY-MM-DD" of [t] in Algiers.
String algiersDay(DateTime t) {
  final a = algiers(t);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${a.year}-${two(a.month)}-${two(a.day)}';
}

/// "HH:mm" of [t] in Algiers, Western digits.
String algiersTime(DateTime t) {
  final a = algiers(t);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(a.hour)}:${two(a.minute)}';
}

/// "1:02:03" / "02:03" countdown, Western digits.
String countdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// One game of a day file.
class NbGame {
  const NbGame({
    required this.id,
    required this.streams,
    required this.subject,
    required this.startsAt,
    required this.n,
    this.bacNight = false,
    this.shared = false,
    this.rounds = const {},
    this.replayUntil,
  });

  factory NbGame.fromJson(Map<String, dynamic> j) {
    final start = _ms(j['starts_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return NbGame(
      id: '${j['id'] ?? ''}',
      streams: [for (final s in (j['streams'] as List?) ?? const []) '$s'],
      subject: '${j['subject'] ?? ''}',
      startsAt: start,
      n: _int(j['n'], 15),
      bacNight: j['bac_night'] == true,
      shared: j['shared'] == true,
      rounds: {for (final e in asMap(j['rounds']).entries) e.key: _int(e.value)},
      replayUntil: _ms(j['replay_until']),
    );
  }

  final String id, subject;
  final List<String> streams;
  final DateTime startsAt;
  final int n;
  final bool bacNight, shared;
  final Map<String, int> rounds;
  final DateTime? replayUntil;

  /// The lobby opens 10 minutes before (kl-live host.js LOBBY_OPEN_MS).
  DateTime get lobbyOpens => startsAt.subtract(const Duration(minutes: 10));

  /// After this the game is surely over (kl-live keeps it 25 min in /next).
  DateTime get over => startsAt.add(const Duration(minutes: 30));

  DateTime get replayEnd => replayUntil ?? startsAt.add(const Duration(hours: 24));

  bool forStream(String stream) => streams.contains(stream);
}

/// A day file: `v1/nb/<YYYY-MM-DD>.json`.
class NbDay {
  const NbDay({required this.day, required this.games});

  factory NbDay.fromJson(Map<String, dynamic> j) => NbDay(
    day: '${j['day'] ?? ''}',
    games: [for (final g in asMaps(j['games'])) NbGame.fromJson(g)],
  );

  final String day;
  final List<NbGame> games;

  /// The student's game of that day (their stream's, or the shared one).
  NbGame? gameFor(String stream) =>
      games.where((g) => g.forStream(stream) && !g.shared).firstOrNull ??
      games.where((g) => g.forStream(stream)).firstOrNull;
}

/// What the lobby / Home card show.
enum NbStatus { game, noGame, friday, off, offline }

class NbTonight {
  const NbTonight({required this.status, this.game, this.replay, this.day = ''});

  final NbStatus status;

  /// Tonight's game for the student (until it is over).
  final NbGame? game;

  /// Yesterday's game, ended, still replayable.
  final NbGame? replay;
  final String day;

  /// Finds a game we know by id (tonight's or the replay).
  NbGame? byId(String id) =>
      game?.id == id ? game : replay?.id == id ? replay : null;
}

/// Decides tonight's state from the switch, today's and yesterday's day files.
/// [today] null = could not load (offline, no copy).
NbTonight decideTonight({
  required DateTime now,
  required String stream,
  required bool enabled,
  required NbDay? today,
  NbDay? yesterday,
}) {
  final day = algiersDay(now);
  if (!enabled) return NbTonight(status: NbStatus.off, day: day);
  final y = yesterday?.gameFor(stream);
  final replay = y != null && now.isAfter(y.over) && now.isBefore(y.replayEnd) ? y : null;
  if (today == null) return NbTonight(status: NbStatus.offline, replay: replay, day: day);
  final g = today.gameFor(stream);
  if (g != null && now.isBefore(g.over)) {
    return NbTonight(status: NbStatus.game, game: g, replay: replay, day: day);
  }
  // Friday: no Night Battle (Algiers weekday)
  final friday = algiers(now).weekday == DateTime.friday;
  return NbTonight(status: friday ? NbStatus.friday : NbStatus.noGame, replay: replay, day: day);
}

// ------------------------------------------------------------ live messages

/// A question as kl-live sends it (no answer).
class NbQuestion {
  const NbQuestion({
    required this.i,
    required this.n,
    required this.round,
    required this.kind,
    required this.text,
    required this.opts,
    required this.readMs,
    required this.ansMs,
    required this.tOpen,
    this.bac,
    this.answered,
    this.fig,
  });

  factory NbQuestion.fromJson(Map<String, dynamic> j) => NbQuestion(
    i: _int(j['i']),
    n: _int(j['n'], 1),
    round: '${j['round'] ?? ''}',
    kind: '${j['kind'] ?? 'concept'}',
    text: '${j['text'] ?? ''}',
    opts: [for (final o in (j['opts'] as List?) ?? const []) '$o'],
    readMs: _int(j['read_ms'], 3000),
    ansMs: _int(j['ans_ms'], 15000),
    tOpen: _int(j['t_open']),
    bac: j['bac'] is int ? j['bac'] as int : null,
    answered: j['answered'] is int ? j['answered'] as int : null,
    fig: j['fig'] is Map ? asMap(j['fig']) : null,
  );

  final int i, n, readMs, ansMs;

  /// Server clock (ms) when the options open.
  final int tOpen;
  final String round, kind, text;
  final List<String> opts;

  /// Real bac year (only real bac questions have one).
  final int? bac;

  /// Snapshot after a reconnect: my answer already sent, if any.
  final int? answered;

  /// Figure (same shape as a lesson question's figure: {asset: {svg, height, alt}}).
  final Map<String, dynamic>? fig;

  NbQuestion withFig(Map<String, dynamic>? f) => f == null || fig != null
      ? this
      : NbQuestion(i: i, n: n, round: round, kind: kind, text: text, opts: opts, readMs: readMs, ansMs: ansMs,
          tOpen: tOpen, bac: bac, answered: answered, fig: f);

  int get tClose => tOpen + ansMs;
}

/// My line after a reveal: [ok, pts, score, rank, delta, streak].
class NbMe {
  const NbMe({
    required this.ok,
    required this.pts,
    required this.score,
    required this.rank,
    required this.delta,
    required this.streak,
    this.speed = 0,
    this.aboveName,
    this.aboveGap,
    this.belowName,
    this.belowGap,
  });

  /// [ok, pts, score, rank, delta, streak, speed, aboveName, aboveGap, belowName, belowGap] (the last five are
  /// optional: older servers send six).
  static NbMe? fromJson(Object? v) {
    if (v is! List || v.length < 6) return null;
    Object? at(int k) => k < v.length ? v[k] : null;
    return NbMe(
      ok: _int(v[0]),
      pts: _int(v[1]),
      score: _int(v[2]),
      rank: _int(v[3]),
      delta: _int(v[4]),
      streak: _int(v[5]),
      speed: _int(at(6)),
      aboveName: at(7) is String ? at(7) as String : null,
      aboveGap: at(8) is num ? (at(8) as num).toInt() : null,
      belowName: at(9) is String ? at(9) as String : null,
      belowGap: at(10) is num ? (at(10) as num).toInt() : null,
    );
  }

  /// 1 right, 0 wrong, -1 no answer.
  final int ok;
  final int pts, score, rank, delta, streak;

  /// Speed bonus inside [pts].
  final int speed;

  /// The player just above me (username only) and the points I need to pass them.
  final String? aboveName;
  final int? aboveGap;

  /// The player just below me and my lead.
  final String? belowName;
  final int? belowGap;
}

class NbReveal {
  const NbReveal({required this.i, required this.correct, required this.dist, required this.right, this.n});

  factory NbReveal.fromJson(Map<String, dynamic> j) => NbReveal(
    i: _int(j['i']),
    correct: _int(j['correct']),
    dist: [for (final d in (j['dist'] as List?) ?? const []) _int(d)],
    right: _int(j['right']),
    n: j['n'] is num ? (j['n'] as num).toInt() : null,
  );

  final int i, correct, right;

  /// Real number of players, only when the server sends it (>= 50).
  final int? n;

  /// % of players per option.
  final List<int> dist;
}

/// One row of a top list: username + avatar + score (never a wilaya).
class NbPlayer {
  const NbPlayer({required this.name, required this.score, this.rank, this.avatar});

  factory NbPlayer.fromJson(Map<String, dynamic> j) => NbPlayer(
    name: '${j['n'] ?? ''}',
    score: _int(j['s']),
    rank: j['r'] is int ? j['r'] as int : null,
    avatar: j['a'] is String ? j['a'] as String : null,
  );

  final String name;
  final int score;
  final int? rank;
  final String? avatar;
}

class NbTop {
  const NbTop({required this.top10, this.n, this.t10 = 0});

  factory NbTop.fromJson(Map<String, dynamic> j) => NbTop(
    top10: [
      for (final p in asMaps(j['top10'] ?? j['top5'])) NbPlayer.fromJson(p),
    ],
    n: j['n'] is num ? (j['n'] as num).toInt() : null,
    t10: _int(j['t10']),
  );

  /// Live top 10 (username + avatar + score).
  final List<NbPlayer> top10;

  /// Real number of players, only when >= 50.
  final int? n;
  final int t10;
}

/// Wilaya battle line: only an average per wilaya, as the server sends it.
class NbWilaya {
  const NbWilaya({required this.code, required this.avg, required this.players});

  factory NbWilaya.fromJson(Map<String, dynamic> j) =>
      NbWilaya(code: _int(j['w']), avg: _int(j['avg']), players: _int(j['n']));

  final int code, avg, players;
}

/// My final line (end message "me").
class NbFinal {
  const NbFinal({
    required this.rank,
    required this.score,
    required this.pct,
    required this.correct,
    required this.golden,
    required this.rounds,
    this.league,
  });

  static NbFinal? fromJson(Object? v) {
    if (v is! Map) return null;
    final j = asMap(v);
    return NbFinal(
      rank: _int(j['rank']),
      score: _int(j['score']),
      pct: _int(j['pct']),
      correct: _int(j['correct']),
      golden: j['golden'] == true,
      rounds: {for (final e in asMap(j['rounds']).entries) e.key: _int(e.value)},
      league: j['league'] is num ? (j['league'] as num).toInt() : null,
    );
  }

  final int rank, score, pct, correct;

  /// League (division) points this game added, when the server sends them.
  final int? league;
  final bool golden;
  final Map<String, int> rounds;
}

class NbEnd {
  const NbEnd({
    required this.podium,
    required this.top50,
    required this.wilayas,
    this.n,
    this.me,
  });

  factory NbEnd.fromJson(Map<String, dynamic> j) => NbEnd(
    podium: [for (final p in asMaps(j['podium'])) NbPlayer.fromJson(p)],
    top50: [for (final p in asMaps(j['top50'])) NbPlayer.fromJson(p)],
    wilayas: [for (final w in asMaps(j['wilayas'])) NbWilaya.fromJson(w)],
    n: j['n'] is num ? (j['n'] as num).toInt() : null,
    me: NbFinal.fromJson(j['me']),
  );

  final List<NbPlayer> podium, top50;
  final List<NbWilaya> wilayas;

  /// Real number of players, only when >= 50.
  final int? n;
  final NbFinal? me;
}

/// A question with its answer: the report (missed) and the replay.
class NbSolved {
  const NbSolved({
    required this.round,
    required this.text,
    required this.opts,
    required this.correct,
    required this.sol,
    this.kind = 'concept',
    this.bac,
    this.readMs = 3000,
    this.ansMs = 15000,
    this.fig,
  });

  factory NbSolved.fromJson(Map<String, dynamic> j) => NbSolved(
    round: '${j['round'] ?? ''}',
    kind: '${j['kind'] ?? 'concept'}',
    text: '${j['text'] ?? ''}',
    opts: [for (final o in (j['opts'] as List?) ?? const []) '$o'],
    correct: _int(j['correct']),
    sol: '${j['sol'] ?? ''}',
    bac: j['bac'] is int ? j['bac'] as int : null,
    readMs: _int(j['read_ms'], 3000),
    ansMs: _int(j['ans_ms'], 15000),
    fig: j['fig'] is Map ? asMap(j['fig']) : null,
  );

  final Map<String, dynamic>? fig;
  final String round, kind, text, sol;
  final List<String> opts;
  final int correct, readMs, ansMs;
  final int? bac;
}

/// `GET /live/<id>/report`.
class NbReport {
  const NbReport({
    required this.played,
    required this.missed,
    this.rank,
    this.score,
    this.correct,
    this.n,
    this.golden = false,
  });

  factory NbReport.fromJson(Map<String, dynamic> j) => NbReport(
    played: j['played'] == true,
    rank: j['rank'] is int ? j['rank'] as int : null,
    score: j['score'] is int ? j['score'] as int : null,
    correct: j['correct'] is int ? j['correct'] as int : null,
    n: j['n'] is int ? j['n'] as int : null,
    golden: j['golden'] == true,
    missed: [for (final q in asMaps(j['missed'])) NbSolved.fromJson(q)],
  );

  final bool played, golden;
  final int? rank, score, correct, n;
  final List<NbSolved> missed;
}

/// `GET /live/<id>/replay`.
class NbReplay {
  const NbReplay({required this.questions, required this.replayUntil, this.subject = ''});

  factory NbReplay.fromJson(Map<String, dynamic> j) => NbReplay(
    subject: '${j['subject'] ?? ''}',
    replayUntil: _ms(j['replay_until']),
    questions: [for (final q in asMaps(j['questions'])) NbSolved.fromJson(q)],
  );

  final String subject;
  final DateTime? replayUntil;
  final List<NbSolved> questions;
}

/// The fixed reactions kl-live accepts (shard.js EMOJIS). No free text.
const nbReactions = ['🔥', '👏', '😳', '💪', '😂', '❤️'];
