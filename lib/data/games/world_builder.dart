import 'dart:math' as math;

import '../learning/option_order.dart' show keepsNaturalOrder;
import 'play_question.dart';

/// Stable 32-bit hash (FNV-1a) of [s]: the same seed on every phone and
/// every app version (String.hashCode is not guaranteed to be).
int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// What a level asks (GAMES_BRIEF A): 1-2 warm-up, 3 speed true/false,
/// 4-5 calculations / concepts, 6 find the mistake, 7 survival (3
/// mistakes), 8 breather, 9 time attack (2 min), 10 boss (real bac).
enum LevelMode {
  warmUp,
  speedTf,
  classic,
  findMistake,
  survival,
  breather,
  timeAttack,
  boss;

  /// Plays with the classic rules (one question at a time, a timer each).
  bool get classicRules =>
      this == warmUp || this == classic || this == breather || this == boss;
}

/// The design of the 10 levels of a world.
const worldPlan = [
  LevelMode.warmUp,
  LevelMode.warmUp,
  LevelMode.speedTf,
  LevelMode.classic,
  LevelMode.classic,
  LevelMode.findMistake,
  LevelMode.survival,
  LevelMode.breather,
  LevelMode.timeAttack,
  LevelMode.boss,
];

/// Questions per game (GAMES_BRIEF F). [bacExercise] = only items of a
/// real bac exam (up to 10).
enum GameLength {
  quick(5),
  normal(10),
  long(15),
  bacExercise(10);

  const GameLength(this.count);
  final int count;
}

/// Per level pool (anti-cramming E: ~30 per level, 10 drawn).
const levelPoolMax = 30;

/// A boss needs at least this many real bac items, else it is a classic
/// "final" level (honest: no crown "real bac" without real bac items).
const bossMin = 3;

class LevelSpec {
  const LevelSpec({
    required this.number,
    required this.planned,
    required this.mode,
    required this.pool,
    this.note,
  });

  /// 1..10 in its world.
  final int number;

  /// What the plan wanted, and what the content allows ([mode]).
  final LevelMode planned, mode;
  final List<PlayQuestion> pool;

  /// Why [mode] differs from [planned] (for the report / debug).
  final String? note;

  bool get isBoss => mode == LevelMode.boss;

  /// How many real bac items the pool has (the «Bac exercise» length).
  int get bacItems => pool.where((q) => q.bacYear != null).length;
}

class World {
  const World({
    required this.chapterRef,
    required this.number,
    required this.title,
    required this.levels,
    required this.poolSize,
  });

  final String chapterRef;

  /// Chapter number (1-based) and its title in the UI language.
  final int number;
  final String title;
  final List<LevelSpec> levels;

  /// Playable questions of the chapter (resolved from the pool).
  final int poolSize;
}

/// Questions of [all] ordered by a seeded hash (stable for a user).
List<PlayQuestion> _seeded(Iterable<PlayQuestion> all, String seed) {
  final list = all.toList()
    ..sort((a, b) {
      final c = stableHash('$seed|${a.id}').compareTo(stableHash('$seed|${b.id}'));
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  return list;
}

/// Statements for speed true/false must be read in 10 s.
bool _shortEnough(PlayQuestion q) {
  final longest = q.options.fold(0, (a, o) => math.max(a, wordCount(o)));
  return wordCount(q.prompt) + longest <= 32;
}

/// Builds the 10 levels of a chapter from its playable questions.
/// Deterministic for ([seed], questions). Levels never invent content: a
/// mode the pool cannot fill honestly becomes classic (with a [note]).
World buildWorld({
  required String chapterRef,
  required int number,
  required String title,
  required List<PlayQuestion> questions,
  required int seed,
}) {
  final all = questions.where(playable).toList();
  final easy = all.where((q) => q.level == 1 && q.kind != 'boss').toList();
  final mid = all.where((q) => q.level <= 2 && q.kind != 'boss').toList();
  final calc = all.where((q) => q.kind == 'short_calc').toList();
  final concept = all.where((q) => q.kind == 'concept').toList();
  final hard = all.where((q) => q.level >= 2 && q.kind != 'boss').toList();
  final bac = all.where((q) => q.kind == 'boss' || q.bacYear != null).toList();

  List<PlayQuestion> fill(List<PlayQuestion> first, String tag) {
    final s = '$seed|$chapterRef|$tag';
    final out = _seeded(first, s);
    if (out.length < levelPoolMax) {
      // top up from the rest of the chapter (still this chapter, real items)
      final ids = {for (final q in out) q.id};
      out.addAll(_seeded(all.where((q) => !ids.contains(q.id) && q.kind != 'boss'), s));
    }
    return out.take(levelPoolMax).toList();
  }

  final levels = <LevelSpec>[];
  for (var i = 0; i < worldPlan.length; i++) {
    final planned = worldPlan[i];
    final n = i + 1;
    var mode = planned;
    String? note;
    List<PlayQuestion> pool;
    switch (planned) {
      case LevelMode.warmUp:
        pool = fill(easy.where((q) => q.kind == 'recall').toList(), 'L$n');
      case LevelMode.speedTf:
        final tf = mid.where(_shortEnough).toList();
        if (tf.length < 5) {
          mode = LevelMode.classic;
          note = 'speed_tf: ${tf.length} short items';
          pool = fill(mid, 'L$n');
        } else {
          pool = _seeded(tf, '$seed|$chapterRef|L$n').take(levelPoolMax).toList();
        }
      case LevelMode.classic:
        // 4 = calculations first, 5 = concepts first ("calc / concepts")
        final first = n == 4
            ? [...calc, ...concept]
            : [...concept, ...calc];
        pool = fill(first.isEmpty ? hard : first, 'L$n');
      case LevelMode.findMistake:
        final fix = all.where((q) => q.options.length >= 3 && q.kind != 'boss').toList();
        if (fix.length < 5) {
          mode = LevelMode.classic;
          note = 'find_mistake: ${fix.length} items with 3+ options';
          pool = fill(hard, 'L$n');
        } else {
          pool = _seeded(fix, '$seed|$chapterRef|L$n').take(levelPoolMax).toList();
        }
      case LevelMode.survival:
        pool = fill(hard, 'L$n');
      case LevelMode.breather:
        pool = fill(easy, 'L$n');
      case LevelMode.timeAttack:
        pool = fill(mid, 'L$n');
      case LevelMode.boss:
        if (bac.length < bossMin) {
          mode = LevelMode.classic;
          note = 'boss: ${bac.length} real bac items';
          pool = fill(all.where((q) => q.level == 3).toList(), 'L$n');
        } else {
          // all of them: the boss draws unseen ones first
          pool = _seeded(bac, '$seed|$chapterRef|L$n');
        }
    }
    levels.add(LevelSpec(number: n, planned: planned, mode: mode, pool: pool, note: note));
  }
  return World(
    chapterRef: chapterRef,
    number: number,
    title: title,
    levels: levels,
    poolSize: all.length,
  );
}

/// [mode] as played: the switch p2_game_modes off = every level plays
/// with the classic rules (the boss keeps its real bac items).
LevelMode playedMode(LevelMode mode, {required bool modesOn}) =>
    modesOn || mode.classicRules ? mode : LevelMode.classic;

/// How many questions a game draws.
int questionCount(LevelMode mode, GameLength length) => switch (mode) {
  // 2 minutes: enough questions never to run out
  LevelMode.timeAttack => 30,
  // survival goes on until 3 mistakes or the end of the list
  LevelMode.survival => math.max(length.count, 15),
  _ => length.count,
};

/// Draws [n] questions from [level]'s pool: never-seen first (anti-
/// cramming; the boss too), then seen ones in the seeded order.
/// Deterministic for (seed, attempt). The game screens use [drawForPlay]
/// (a fresh draw every play, never the last set again).
List<PlayQuestion> drawQuestions(
  LevelSpec level,
  int n, {
  required Set<String> seen,
  required int seed,
  int attempt = 0,
  bool bacOnly = false,
}) {
  var pool = bacOnly ? level.pool.where((q) => q.bacYear != null).toList() : level.pool;
  if (pool.isEmpty) pool = level.pool;
  final order = _seeded(pool, '$seed|${level.number}|draw$attempt');
  final unseen = order.where((q) => !seen.contains(q.id)).toList();
  final again = order.where((q) => seen.contains(q.id)).toList();
  final picked = [...unseen, ...again].take(n).toList();
  // same concept in several forms: spread one concept across the game
  // instead of two in a row
  return _spreadConcepts(picked);
}

/// The draw of ONE play on the phone (anti-cramming E, founder test of
/// build 15: «Play again» must never give the same game). A fresh
/// [random] every play (not a fixed seed), and the ids of the previous
/// play of this level ([lastSet]) go last:
///   1. never seen and not in the last game, 2. seen before but not in the
///   last game, 3. the last game's questions (only when the pool is small).
/// Each group is shuffled. Pool of 30, 10 drawn: two plays in a row share
/// no question. Pool smaller than 2 x [n]: as few repeats as possible, and
/// the order is never the same as last time.
List<PlayQuestion> drawForPlay(
  LevelSpec level,
  int n, {
  required Set<String> seen,
  required List<String> lastSet,
  required math.Random random,
  bool bacOnly = false,
  List<String>? brainOrder,
}) {
  var pool = bacOnly ? level.pool.where((q) => q.bacYear != null).toList() : level.pool;
  if (pool.isEmpty) pool = level.pool;
  final last = lastSet.toSet();
  final fresh = <PlayQuestion>[], seenOnly = <PlayQuestion>[], again = <PlayQuestion>[];
  for (final q in pool) {
    if (last.contains(q.id)) {
      again.add(q);
    } else if (seen.contains(q.id)) {
      seenOnly.add(q);
    } else {
      fresh.add(q);
    }
  }
  // Brain V1 stage 2 (spec 13, brain on only): inside each group the
  // student's order (closest to 85 % first) instead of a shuffle; served as is
  if (brainOrder != null) {
    final rank = {for (var i = 0; i < brainOrder.length; i++) brainOrder[i]: i};
    int byBrain(PlayQuestion a, PlayQuestion b) => (rank[a.id] ?? 1 << 30).compareTo(rank[b.id] ?? 1 << 30);
    return [...(fresh..sort(byBrain)), ...(seenOnly..sort(byBrain)), ...(again..sort(byBrain))].take(n).toList();
  }
  final picked = [
    ...(fresh..shuffle(random)),
    ...(seenOnly..shuffle(random)),
    ...(again..shuffle(random)),
  ].take(n).toList();
  var out = _spreadConcepts(picked);
  // small pool: the same questions came back; at least never the same order
  for (var i = 0; i < 6 && out.length > 1 && _sameOrder(out, lastSet); i++) {
    out = _spreadConcepts(picked..shuffle(random));
  }
  return out;
}

bool _sameOrder(List<PlayQuestion> qs, List<String> ids) {
  if (qs.length != ids.length) return false;
  for (var i = 0; i < qs.length; i++) {
    if (qs[i].id != ids[i]) return false;
  }
  return true;
}

List<PlayQuestion> _spreadConcepts(List<PlayQuestion> qs) {
  final out = <PlayQuestion>[];
  final rest = [...qs];
  while (rest.isNotEmpty) {
    final last = out.isEmpty ? null : out.last.concept;
    final i = rest.indexWhere((q) => q.concept == null || q.concept != last);
    out.add(rest.removeAt(i < 0 ? 0 : i));
  }
  return out;
}

/// How an item is shown in a game.
enum ItemKind { mcq, trueFalse, fixMistake }

/// One question as played: options already shuffled, true/false and
/// "find the mistake" derived honestly from the real item.
class GameItem {
  const GameItem({
    required this.source,
    required this.kind,
    required this.prompt,
    required this.options,
    required this.correct,
    this.claim,
    this.optionOrder = const [],
  });

  final PlayQuestion source;
  final ItemKind kind;
  final String prompt;

  /// Shown options. For [ItemKind.trueFalse]: empty (the screen shows
  /// True / False; index 0 = true).
  final List<String> options;
  final int correct;

  /// True/false: the answer proposed with the question. Find the mistake:
  /// the WRONG answer proposed (it is always one of the wrong options).
  final String? claim;

  /// Shown option -> source option index (mcq / fix).
  final List<int> optionOrder;

  String get solution => source.solution;
  String get rightAnswer => source.options[source.correct];
}

List<int> _shuffled(int n, math.Random r) => List<int>.generate(n, (i) => i)..shuffle(r);

/// The items of one game, from drawn questions and the played mode.
List<GameItem> itemsFor(List<PlayQuestion> qs, LevelMode mode, int seed) {
  final r = math.Random(seed);
  return [
    for (final q in qs)
      switch (mode) {
        LevelMode.speedTf => trueFalseOf(q, r),
        LevelMode.findMistake when q.options.length >= 3 => fixMistakeOf(q, r),
        _ => mcqOf(q, r),
      },
  ];
}

GameItem mcqOf(PlayQuestion q, math.Random r) {
  final mixed = _shuffled(q.options.length, r);
  final order = keepsNaturalOrder(q.options) ? ([...mixed]..sort()) : mixed;
  return GameItem(
    source: q,
    kind: ItemKind.mcq,
    prompt: q.prompt,
    options: [for (final i in order) q.options[i]],
    correct: order.indexOf(q.correct),
    optionOrder: order,
  );
}

/// Statement = the question + ONE of its real options; true iff that
/// option is the correct one (half the time each).
GameItem trueFalseOf(PlayQuestion q, math.Random r) {
  final showRight = r.nextBool();
  final wrong = [
    for (var i = 0; i < q.options.length; i++)
      if (i != q.correct) i,
  ];
  final shown = showRight ? q.correct : wrong[r.nextInt(wrong.length)];
  return GameItem(
    source: q,
    kind: ItemKind.trueFalse,
    prompt: q.prompt,
    options: const [],
    claim: q.options[shown],
    correct: showRight ? 0 : 1,
  );
}

/// A proposed answer that is one of the real WRONG options; the student
/// picks the right one among the other options.
GameItem fixMistakeOf(PlayQuestion q, math.Random r) {
  final wrong = [
    for (var i = 0; i < q.options.length; i++)
      if (i != q.correct) i,
  ];
  final claimed = wrong[r.nextInt(wrong.length)];
  final rest = [
    for (var i = 0; i < q.options.length; i++)
      if (i != claimed) i,
  ]..shuffle(r);
  return GameItem(
    source: q,
    kind: ItemKind.fixMistake,
    prompt: q.prompt,
    claim: q.options[claimed],
    options: [for (final i in rest) q.options[i]],
    correct: rest.indexOf(q.correct),
    optionOrder: rest,
  );
}
