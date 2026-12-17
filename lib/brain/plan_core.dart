// Brain V1 stage 2: the picker and its session (spec BRAIN_V1_SPEC.md sections 8-9, 10.4).
// Pure Dart port of tools/brain/brain_plan.py. No clock, no network, no Flutter.
// Must replay tools/brain/vectors/picker.json pick by pick (test/brain/plan_vectors_test.dart).
import 'dart:math' as math;

import 'bac_cap.dart';
import 'elo.dart';
import 'fsrs.dart';
import 'skill_levels.dart';

export 'bac_cap.dart' show hash31, m31;

// ---------------------------------------------------------------------------
// Parameters (spec 8.2)
// ---------------------------------------------------------------------------

class PlanParams {
  const PlanParams({
    this.targetP = 0.85,
    this.easyP = 0.95,
    this.shares = const [('review', 0.40), ('ready', 0.30), ('weak', 0.30)],
    this.repeatSkillFactor = 0.5,
    this.readyRankFactor = 0.85,
    this.overheadS = 4,
    this.keyIdeaS = 20,
    this.workedExampleS = 60,
    this.videoS = 90,
    this.graceS = 120,
    this.newCardsMin = 2,
    this.safeAfterMisses = 2,
    this.hintBelowP = 0.75,
    this.hintB = 1.0,
    this.floorP = 0.60,
    this.fallbackFloorP = 0.50,
    this.ladderMisses = 2,
    this.videos = false,
    this.daily5MinP = 0.5,
    this.shortPlanFraction = 0.6,
    this.extraMinutes = 5,
    this.extraMaxPerDay = 2,
    this.d5HintFirstDays = 0,
    this.d5HintFirstN = 4,
    this.d5FocusMin = 0,
  });

  final double targetP;
  final double easyP;
  final List<(String, double)> shares;
  final double repeatSkillFactor;
  final double readyRankFactor;
  final double overheadS;
  final double keyIdeaS;
  final double workedExampleS;
  final double videoS;
  final double graceS;
  final int newCardsMin;
  final int safeAfterMisses;
  final double hintBelowP;
  final double hintB;
  final double floorP;
  final double fallbackFloorP;
  final int ladderMisses;
  final bool videos;
  final double daily5MinP;
  final double shortPlanFraction;
  final int extraMinutes;
  final int extraMaxPerDay;

  /// Simulator trials (round 3, advisor 17 Dec evening), mirrored from brain_plan.py PARAMS. DEFAULT OFF and not
  /// implemented in the app (the simulator rejected them): (b) hint first in the first N days, (c) Daily 5 from focus.
  final int d5HintFirstDays;
  final int d5HintFirstN;
  final int d5FocusMin;

  PlanParams copyWith({bool? videos, double? hintBelowP, double? hintB}) => PlanParams(
        targetP: targetP,
        easyP: easyP,
        shares: shares,
        repeatSkillFactor: repeatSkillFactor,
        readyRankFactor: readyRankFactor,
        overheadS: overheadS,
        keyIdeaS: keyIdeaS,
        workedExampleS: workedExampleS,
        videoS: videoS,
        graceS: graceS,
        newCardsMin: newCardsMin,
        safeAfterMisses: safeAfterMisses,
        hintBelowP: hintBelowP ?? this.hintBelowP,
        hintB: hintB ?? this.hintB,
        floorP: floorP,
        fallbackFloorP: fallbackFloorP,
        ladderMisses: ladderMisses,
        videos: videos ?? this.videos,
        daily5MinP: daily5MinP,
        shortPlanFraction: shortPlanFraction,
        extraMinutes: extraMinutes,
        extraMaxPerDay: extraMaxPerDay,
        d5HintFirstDays: d5HintFirstDays,
        d5HintFirstN: d5HintFirstN,
        d5FocusMin: d5FocusMin,
      );
}

const PlanParams planParams = PlanParams();
const List<String> planGroups = ['review', 'ready', 'weak'];
const List<int> minuteChoices = [10, 15, 20, 30];
const int defaultMinutes = 15;

// ---------------------------------------------------------------------------
// Deterministic randomness and rounding (spec 8.1)
// ---------------------------------------------------------------------------

// hash31 and m31 live in bac_cap.dart (Python: brain_core.hash31) and are re-exported above.

/// Park-Miller minimal standard (x = x * 48271 mod 2^31-1).
class Rng {
  Rng(int seed) : x = (seed % m31) == 0 ? 1 : seed % m31;
  int x;
  int nextInt() => x = (x * 48271) % m31;
  double nextFloat() => nextInt() / m31;
  int below(int n) => (nextFloat() * n).floor();
}

/// Half-up rounding: floor(x * 10^d + 0.5) / 10^d. Never banker's rounding.
double rnd(double x, int digits) {
  final m = math.pow(10, digits).toDouble();
  return (x * m + 0.5).floorToDouble() / m;
}

/// Lexicographic compare of key tuples (num / bool / String / null last-never used).
int compareKeys(List<Object?> a, List<Object?> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    int c;
    if (x is num && y is num) {
      c = x.compareTo(y);
    } else if (x is bool && y is bool) {
      c = (x ? 1 : 0) - (y ? 1 : 0);
    } else if (x is String && y is String) {
      c = x.compareTo(y);
    } else {
      c = 0;
    }
    if (c != 0) return c;
  }
  return a.length - b.length;
}

// ---------------------------------------------------------------------------
// Inputs (spec 8.3)
// ---------------------------------------------------------------------------

class PlanSkill {
  const PlanSkill({required this.id, this.chapter, this.order = 0, this.prereqs = const [], this.bacPriority, this.title});
  final String id;
  final String? chapter;
  final int order;
  final List<String> prereqs;
  final String? bacPriority;
  final String? title;
}

class PlanItem {
  const PlanItem({
    required this.id,
    required this.kind,
    required this.skill,
    this.difficulty,
    this.expectedTimeS,
    this.mc = const {},
    this.b,
  });

  final String id;

  /// 'q' (question) or 'card'.
  final String kind;
  final String? skill;
  final int? difficulty;
  final num? expectedTimeS;

  /// {wrong option index as text: misconception id}
  final Map<String, String> mc;
  final double? b;

  bool get isCard => kind == 'card';
}

double itemB(PlanItem it) => it.b ?? bFromDifficulty(it.difficulty);

double cardP(FsrsCard card, int today, Fsrs fsrs) {
  final t = math.max(0, today - card.last);
  return t > 0 ? fsrs.retrievability(t, card.s) : 1.0;
}

double questionP(PlanItem item, Map<String, SkillRating> states, [double prior = 0.0]) {
  final st = states[item.skill];
  return pSuccess(st?.theta ?? prior, itemB(item));
}

/// Spec 9.1: mean theta of the module's skills with n >= 2 when there are at least 3; else [fallback]: 0, or in a
/// day across subjects the stream prior (spec 10.7, [streamPrior]).
double studentPrior(Map<String, SkillRating> states, List<String> skillIds, [double fallback = 0.0]) {
  final th = [
    for (final s in skillIds)
      if (states[s] != null && states[s]!.n >= 2) states[s]!.theta,
  ];
  if (th.length < 3) return fallback;
  var sum = 0.0;
  for (final t in th) {
    sum += t;
  }
  return sum / th.length;
}

double estSeconds(PlanItem item, double speed, [PlanParams params = planParams]) {
  final e = (item.expectedTimeS == null || item.expectedTimeS == 0) ? defaultExpectedTimeS : item.expectedTimeS!.toDouble();
  return e * speed + params.overheadS;
}

double bacNorm(Map<String, double> bacPoints) {
  var m = 0.0;
  for (final v in bacPoints.values) {
    if (v > m) m = v;
  }
  return m;
}

double? weeksLeft(int today, int? bacDay) => bacDay == null ? null : (bacDay - today) / 7.0;

/// Spec 9.2: 0.5 + f x urgency + priority bonus.
double bacWeight(String skill, Map<String, double> bacPoints, String? bacPriority, double? wl, double norm) {
  final pts = bacPoints[skill] ?? 0.0;
  final f = norm > 0 ? pts / norm : 0.0;
  final urgency = wl == null ? 1.0 : 1.0 + math.min(1.0, math.max(0.0, (16.0 - wl) / 16.0));
  final prio = switch (bacPriority) { 'high' => 0.3, 'low' => -0.25, _ => 0.0 };
  return 0.5 + f * urgency + prio;
}

/// Spec 10.2: speed = 0.9 speed + 0.1 clamp(time / expected, 0.3, 3).
double speedUpdate(double speed, int timeMs, num? expectedTimeS) {
  final e = (expectedTimeS != null && expectedTimeS > 0) ? expectedTimeS.toDouble() : defaultExpectedTimeS;
  final r = math.min(3.0, math.max(0.3, (timeMs / 1000.0) / e));
  return 0.9 * speed + 0.1 * r;
}

// ---------------------------------------------------------------------------
// Context (spec 9.1)
// ---------------------------------------------------------------------------

class PlanCtx {
  PlanCtx({
    required List<PlanSkill> skills,
    required List<PlanItem> items,
    required this.states,
    required this.cards,
    required this.today,
    Map<String, double>? bacPoints,
    this.bacDay,
    Map<String, int>? itemLastSeen,
    Set<String>? resting,
    this.speed = 1.0,
    Fsrs? fsrs,
    this.params = planParams,
    double priorFallback = 0.0,
    String Function(String item)? cardKey,
  })  : skills = List.unmodifiable(skills),
        cardKey = cardKey ?? _sameKey,
        skillIds = [for (final s in skills) s.id],
        skillInfo = {for (final s in skills) s.id: s},
        bacPoints = bacPoints ?? const {},
        itemLastSeen = itemLastSeen ?? {},
        resting = resting ?? <String>{},
        fsrs = fsrs ?? Fsrs() {
    known = skillIds.toSet();
    rank = {for (var i = 0; i < skillIds.length; i++) skillIds[i]: i};
    this.items = {for (final it in items) it.id: it};
    final sorted = [...items]..sort((a, b) => a.id.compareTo(b.id));
    for (final it in sorted) {
      final target = it.isCard ? cardItems : questions;
      target.putIfAbsent(it.skill ?? '', () => []).add(it);
    }
    norm = bacNorm(this.bacPoints);
    prior = studentPrior(states, skillIds, priorFallback); // fixed for the day
  }

  final List<PlanSkill> skills;
  final List<String> skillIds;
  final Map<String, PlanSkill> skillInfo;
  late final Set<String> known;
  late final Map<String, int> rank;
  late final Map<String, PlanItem> items;
  final Map<String, List<PlanItem>> questions = {};
  final Map<String, List<PlanItem>> cardItems = {};
  final Map<String, SkillRating> states;
  final Map<String, FsrsCard> cards;
  final int today;
  final Map<String, double> bacPoints;
  late final double norm;
  final int? bacDay;
  final Map<String, int> itemLastSeen;
  final Set<String> resting;
  double speed;
  final Fsrs fsrs;
  final PlanParams params;
  late final double prior;

  /// The text the bac cap hashes for a card item (spec 3.2: str(card_id)). The vectors use the item id itself;
  /// the app maps `c:<id>` to `<id>` so the session agrees with the stored review (Brain.reviewCard).
  final String Function(String item) cardKey;
  static String _sameKey(String item) => item;

  double qp(PlanItem it) => questionP(it, states, prior);

  double qpShown(PlanItem it) {
    final p = qp(it);
    if (p >= params.hintBelowP) return p;
    return pSuccess(states[it.skill]?.theta ?? prior, itemB(it) - params.hintB);
  }

  bool reachable(PlanItem it) => qpShown(it) >= params.floorP;

  double bacW(String skill) =>
      bacWeight(skill, bacPoints, skillInfo[skill]?.bacPriority, weeksLeft(today, bacDay), norm);

  SkillLevel levelOfSkill(String s) => levelOf(states[s]);

  bool _ready(String s) => isReady(skillInfo[s]?.prereqs ?? const [], states, knownSkills: known);

  List<String> readySkills() => [
        for (final s in skillIds)
          if (!resting.contains(s) && (questions[s]?.isNotEmpty ?? false) && levelOfSkill(s) == SkillLevel.newSkill && _ready(s)) s,
      ];

  List<String> weakSkills() => [
        for (final s in skillIds)
          if (!resting.contains(s) &&
              (questions[s]?.isNotEmpty ?? false) &&
              (levelOfSkill(s) == SkillLevel.learning || levelOfSkill(s) == SkillLevel.gettingThere))
            s,
      ];

  List<String> dueCards() {
    final ids = cards.keys.toList()..sort();
    return [
      for (final cid in ids)
        if (cards[cid]!.due <= today && (items[cid] == null || !resting.contains(items[cid]!.skill))) cid,
    ];
  }

  List<PlanItem> newCards(String skill) =>
      [for (final it in cardItems[skill] ?? const <PlanItem>[]) if (!cards.containsKey(it.id)) it];

  String? learnSkill() {
    final cands = <String>[];
    for (final s in skillIds) {
      if (resting.contains(s) || !(questions[s]?.isNotEmpty ?? false) || levelOfSkill(s) == SkillLevel.solid) continue;
      if (levelOfSkill(s) != SkillLevel.newSkill && newCards(s).isEmpty) continue;
      if (_ready(s)) cands.add(s);
    }
    return skillPriority(this, 'ready', cands, const {});
  }

  /// Own items for Daily 5 slots (spec 12): due cards closest to target, then one question per weak skill.
  List<({String id, String kind, double p})> daily5Fill([int n = 5]) {
    final t = params.targetP;
    final out = <({String id, String kind, double p})>[];
    final due = dueCards()
      ..sort((a, b) => compareKeys(
            [rnd((cardP(cards[a]!, today, fsrs) - t).abs(), 12), a],
            [rnd((cardP(cards[b]!, today, fsrs) - t).abs(), 12), b],
          ));
    for (final c in due.take(n)) {
      out.add((id: c, kind: 'card', p: cardP(cards[c]!, today, fsrs)));
    }
    final picks = <String, int>{};
    var weak = weakSkills();
    while (out.length < n && weak.isNotEmpty) {
      final s = skillPriority(this, 'weak', weak, picks)!;
      final got = closest(this, questions[s] ?? const [], t, {for (final o in out) o.id}, qp);
      picks[s] = (picks[s] ?? 0) + 1;
      if (got != null) out.add((id: got.$1.id, kind: 'question', p: got.$2));
      if (picks[s]! > 1) weak = [for (final w in weak) if (w != s) w];
    }
    return out;
  }
}

/// Spec 9.4: the skill to work on inside a group.
String? skillPriority(PlanCtx ctx, String group, List<String> skills, Map<String, int> skillPicks) {
  final rf = ctx.params.repeatSkillFactor, kf = ctx.params.readyRankFactor;
  String? best;
  List<Object?>? bestKey;
  for (var rank = 0; rank < skills.length; rank++) {
    final s = skills[rank];
    double pr;
    if (group == 'ready') {
      pr = ctx.bacW(s) * math.pow(kf, rank);
    } else {
      final th = ctx.states[s]?.theta ?? 0.0;
      pr = ctx.bacW(s) * (1.5 - pSuccess(th, 0.0));
    }
    pr *= math.pow(rf, skillPicks[s] ?? 0);
    final key = [-pr, ctx.rank[s]];
    if (bestKey == null || compareKeys(key, bestKey) < 0) {
      best = s;
      bestKey = key;
    }
  }
  return best;
}

/// Spec 9.5: the item with P closest to target; ties: never/oldest seen, hash31(id|day), id.
/// Backlog review order: the largest (1 - P) x bac weight first; ties: id.
(PlanItem, double)? mostForgotten(PlanCtx ctx, Iterable<PlanItem> items, Set<String> used) {
  (PlanItem, double)? best;
  List<Object?>? bestKey;
  for (final it in items) {
    if (used.contains(it.id)) continue;
    final p = cardP(ctx.cards[it.id]!, ctx.today, ctx.fsrs);
    final key = [-rnd((1.0 - p) * ctx.bacW(it.skill ?? ''), 12), it.id];
    if (bestKey == null || compareKeys(key, bestKey) < 0) {
      best = (it, p);
      bestKey = key;
    }
  }
  return best;
}

(PlanItem, double)? closest(
    PlanCtx ctx, Iterable<PlanItem> items, double target, Set<String> used, double Function(PlanItem) pOf) {
  (PlanItem, double)? best;
  List<Object?>? bestKey;
  for (final it in items) {
    if (used.contains(it.id)) continue;
    final p = pOf(it);
    final seen = ctx.itemLastSeen[it.id] ?? -1;
    final key = [rnd((p - target).abs(), 12), seen, hash31('${it.id}|${ctx.today}'), it.id];
    if (bestKey == null || compareKeys(key, bestKey) < 0) {
      best = (it, p);
      bestKey = key;
    }
  }
  return best;
}

// ---------------------------------------------------------------------------
// Picks, blocks and feedback (spec 9.11)
// ---------------------------------------------------------------------------

class Pick {
  Pick({
    required this.item,
    required this.kind,
    required this.skill,
    required this.group,
    required this.reason,
    this.p,
    this.bacWeight,
    this.hint = false,
    this.safe = false,
  });

  final String item;

  /// question | card | key_idea | worked_example | video
  final String kind;
  final String? skill;
  final String group;
  String reason;
  final double? p;
  final double? bacWeight;
  bool hint;
  bool safe;
  double? estS;

  bool get isAnswerable => kind == 'question' || kind == 'card';

  Map<String, Object?> toJson() => {
        'item': item,
        'kind': kind,
        'skill': skill,
        'group': group,
        'reason': reason,
        'p': p,
        'bac_weight': bacWeight,
        'hint': hint,
        'est_s': estS,
      };
}

Pick _pick(PlanItem it, String kind, String group, String reason, double? p, PlanCtx ctx, {bool hint = false}) => Pick(
      item: it.id,
      kind: kind,
      skill: it.skill,
      group: group,
      reason: reason,
      p: p == null ? null : rnd(p, 6),
      bacWeight: it.skill == null ? null : rnd(ctx.bacW(it.skill!), 6),
      hint: hint,
    );

Pick _viewPick(String item, String kind, String skill, String group, String reason, PlanCtx ctx) => Pick(
      item: item,
      kind: kind,
      skill: skill,
      group: group,
      reason: reason,
      bacWeight: rnd(ctx.bacW(skill), 6),
    );

class PlanBlock {
  PlanBlock({
    required this.kind,
    required this.budgetS,
    this.items = const [],
    this.skill,
    this.newCards = const [],
    this.due,
    this.optional = false,
    this.promise,
    this.order,
    this.pastPaper = false,
  });

  /// daily5 | review | learn | practice | mixed
  final String kind;
  final double budgetS;
  final List<String> items;
  final String? skill;
  final List<String> newCards;
  final int? due;
  final bool optional;
  final String? promise;

  /// Review blocks on a backlog day: 'forgotten' (most forgotten x bac weight first, advisor 17 Dec evening).
  final String? order;

  /// Practice blocks in bac mode: the app offers a past bac paper (advisor 17 Dec evening).
  final bool pastPaper;

  Map<String, Object?> toJson() => {
        'kind': kind,
        'budget_s': budgetS,
        if (kind == 'daily5') 'items': items,
        if (kind == 'review') 'due': due,
        if (kind == 'learn') 'skill': skill,
        if (kind == 'learn') 'new_cards': newCards,
        if (kind == 'practice') 'optional': optional,
        if (kind == 'practice') 'promise': promise,
        if (order != null) 'order': order,
        if (pastPaper) 'past_paper': true,
      };

  factory PlanBlock.fromJson(Map<String, dynamic> j) => PlanBlock(
        kind: j['kind'] as String,
        budgetS: (j['budget_s'] as num).toDouble(),
        items: [for (final i in (j['items'] as List? ?? const [])) i as String],
        skill: j['skill'] as String?,
        newCards: [for (final i in (j['new_cards'] as List? ?? const [])) i as String],
        due: (j['due'] as num?)?.toInt(),
        optional: j['optional'] as bool? ?? false,
        promise: j['promise'] as String?,
        order: j['order'] as String?,
        pastPaper: j['past_paper'] as bool? ?? false,
      );
}

class Explanation {
  const Explanation(this.kind, this.misconception);
  final String kind; // misconception | generic
  final String? misconception;
}

/// Spec 9.8: a wrong choice that matches a known misconception shows that explanation.
Explanation explanationFor(PlanItem? item, String? chosen) {
  if (item == null || chosen == null) return const Explanation('generic', null);
  final mc = item.mc[chosen];
  return mc != null ? Explanation('misconception', mc) : const Explanation('generic', null);
}

class Feedback {
  Explanation? explain;
  List<String>? pulled;
}

class LogEntry {
  LogEntry({required this.item, required this.kind, this.skill, this.group, this.reason, this.p, this.correct, this.hint = false, this.safe = false, this.timeMs = 0});
  final String? item;
  final String kind;
  final String? skill;
  final String? group;
  final String? reason;
  final double? p;
  final bool? correct;
  final bool hint;
  final bool safe;
  final int timeMs;
}

class _Ladder {
  int misses = 0;
  int step = 0;
}

// ---------------------------------------------------------------------------
// Session (spec 9 + 10.4)
// ---------------------------------------------------------------------------

class PlanSession {
  /// [carry]: the last answers (right / wrong) of the day's previous segment (spec 10.7): 2 misses there still give
  /// a safe item first here (9.7).
  PlanSession(this.ctx, List<PlanBlock> blocks, this.finishS, {this.mode = 'plan', Iterable<bool> carry = const []})
      : blocks = List.of(blocks),
        carry = List.unmodifiable(carry) {
    _startBlock();
  }

  final PlanCtx ctx;
  final List<PlanBlock> blocks;
  final double finishS;
  final String mode;
  final List<bool> carry;
  double elapsed = 0.0;
  int blockI = 0;
  double blockSpent = 0.0;
  final Set<String> used = {};
  final List<LogEntry> log = [];
  final Map<String, int> skillPicks = {};
  final Map<String, int> groupCounts = {for (final g in planGroups) g: 0};
  final Map<String, _Ladder> _ladder = {};
  Pick? pending;
  List<(String, String)> queue = [];

  /// finish_line | plan_done when over.
  String? ended;

  /// Every pick returned by [next] (for the founder inspector).
  final List<Pick> picks = [];

  bool ladderOpen(String skill) => (_ladder[skill]?.step ?? 0) > 0;

  void _startBlock() {
    blockSpent = 0.0;
    queue = [];
    if (blockI < blocks.length) {
      final b = blocks[blockI];
      if (b.kind == 'daily5') {
        queue = [for (final i in b.items) ('d5', i)];
      } else if (b.kind == 'learn') {
        queue = [('key_idea', b.skill!), for (final c in b.newCards) ('new_card', c)];
      }
    }
  }

  void _nextBlock() {
    blockI++;
    _startBlock();
  }

  PlanBlock? get currentBlock => blockI < blocks.length ? blocks[blockI] : null;

  /// The next pick, or null when the session is over ([ended] says why).
  Pick? next() {
    if (ended != null) return null;
    final prm = ctx.params;
    if (elapsed >= finishS) {
      ended = 'finish_line';
      return null;
    }
    var pk = _ladderPick() ?? _safePick();
    while (pk == null) {
      final b = currentBlock;
      if (b == null) {
        ended = 'plan_done';
        return null;
      }
      if (blockSpent >= b.budgetS && queue.isEmpty) {
        _nextBlock();
        continue;
      }
      pk = _blockPick(b);
      if (pk == null) _nextBlock();
    }
    if (pk.kind == 'question' && !pk.hint && pk.p != null && pk.p! < prm.hintBelowP) {
      pk.hint = true;
      pk.reason += ' + hint first';
    }
    final est = estimate(pk);
    if (elapsed + est > finishS + prm.graceS) {
      ended = 'finish_line';
      return null;
    }
    pk.estS = rnd(est, 3);
    picks.add(pk);
    return pk;
  }

  double estimate(Pick pk) {
    final prm = ctx.params;
    switch (pk.kind) {
      case 'worked_example':
        return prm.workedExampleS;
      case 'key_idea':
        return prm.keyIdeaS;
      case 'video':
        return prm.videoS;
    }
    return estSeconds(ctx.items[pk.item]!, ctx.speed, prm);
  }

  Pick? _blockPick(PlanBlock b) {
    while (queue.isNotEmpty) {
      final (kind, ref) = queue.removeAt(0);
      if (kind == 'key_idea') {
        if (ctx.resting.contains(ref)) continue;
        return _viewPick('key:$ref', 'key_idea', ref, 'learn', 'learn: key idea', ctx);
      }
      final it = ctx.items[ref];
      if (it == null || used.contains(ref) || ctx.resting.contains(it.skill)) continue;
      if (kind == 'new_card') {
        if (ctx.cards.containsKey(ref)) continue;
        return _pick(it, 'card', 'learn', 'learn: new card', ctx.qp(it), ctx);
      }
      if (it.isCard) {
        if (!ctx.cards.containsKey(ref)) continue;
        return _pick(it, 'card', 'daily5', 'daily 5: own due review', cardP(ctx.cards[ref]!, ctx.today, ctx.fsrs), ctx);
      }
      return _pick(it, 'question', 'daily5', 'daily 5', ctx.qp(it), ctx);
    }
    switch (b.kind) {
      case 'daily5':
        return null;
      case 'review':
        return _groupPick('review', forgotten: b.order == 'forgotten');
      case 'learn':
        final s = b.skill!;
        if (ctx.resting.contains(s)) return null;
        return _skillItem(s, 'learn', 'learn: ready skill') ?? _easiestPick([s]);
      case 'practice':
        final pr = b.promise;
        if (pr != null && (skillPicks[pr] ?? 0) == 0 && !ctx.resting.contains(pr) && ctx.weakSkills().contains(pr)) {
          final pk = _skillItem(pr, 'weak', 'weak skill (recap promise)');
          if (pk != null) return pk;
        }
        final first = groupCounts['ready']! < groupCounts['weak']! ? 'ready' : 'weak';
        final second = first == 'ready' ? 'weak' : 'ready';
        return _groupPick(first) ??
            _groupPick(second) ??
            _groupPick('review') ??
            _easiestPick([...ctx.readySkills(), ...ctx.weakSkills()]);
    }
    return _mixedPick() ?? _easiestPick([...ctx.readySkills(), ...ctx.weakSkills()]);
  }

  Pick? _easiestPick(List<String> skills) {
    List<Object?>? bestKey;
    PlanItem? best;
    for (final s in skills) {
      if (ctx.resting.contains(s)) continue;
      for (final q in ctx.questions[s] ?? const <PlanItem>[]) {
        if (used.contains(q.id) || ctx.qpShown(q) < ctx.params.fallbackFloorP) continue;
        final key = [-rnd(ctx.qp(q), 12), ctx.rank[s], q.id];
        if (bestKey == null || compareKeys(key, bestKey) < 0) {
          bestKey = key;
          best = q;
        }
      }
    }
    if (best == null) return null;
    return _pick(best, 'question', 'easiest', 'easiest available', ctx.qp(best), ctx);
  }

  Pick? _mixedPick() {
    final shares = {for (final s in ctx.params.shares) s.$1: s.$2};
    var n = 1;
    for (final v in groupCounts.values) {
      n += v;
    }
    final order = [...planGroups]
      ..sort((a, b) => compareKeys(
            [-(shares[a]! * n - groupCounts[a]!), planGroups.indexOf(a)],
            [-(shares[b]! * n - groupCounts[b]!), planGroups.indexOf(b)],
          ));
    for (final g in order) {
      final pk = _groupPick(g);
      if (pk != null) return pk;
    }
    return null;
  }

  Pick? _groupPick(String group, {bool forgotten = false}) {
    final t = ctx.params.targetP;
    if (group == 'review') {
      final items = [for (final c in ctx.dueCards()) if (ctx.items[c] != null) ctx.items[c]!];
      // backlog: the most forgotten x highest bac weight first (advisor 17 Dec, evening)
      final got = forgotten
          ? mostForgotten(ctx, items, used)
          : closest(ctx, items, t, used, (it) => cardP(ctx.cards[it.id]!, ctx.today, ctx.fsrs));
      if (got == null) return null;
      return _pick(got.$1, 'card', 'review', 'due review', got.$2, ctx);
    }
    final all = group == 'ready' ? ctx.readySkills() : ctx.weakSkills();
    final skills = [
      for (final s in all)
        if ((ctx.questions[s] ?? const <PlanItem>[]).any((q) => !used.contains(q.id) && ctx.reachable(q))) s,
    ];
    final s = skillPriority(ctx, group, skills, skillPicks);
    if (s == null) return null;
    return _skillItem(s, group, group == 'ready' ? 'ready skill' : 'weak skill');
  }

  Pick? _skillItem(String skill, String group, String reason, {double? target, bool hint = false}) {
    final t = target ?? ctx.params.targetP;
    final items = [for (final q in ctx.questions[skill] ?? const <PlanItem>[]) if (ctx.reachable(q)) q];
    final got = closest(ctx, items, t, used, ctx.qp);
    if (got == null) return null;
    return _pick(got.$1, 'question', group, reason, got.$2, ctx, hint: hint);
  }

  // -- struggle ladder (spec 9.6) ---------------------------------------------
  Pick? _ladderPick() {
    final pk = pending;
    pending = null;
    return pk;
  }

  void _planLadder(String skill, double lastB) {
    final prm = ctx.params;
    final lad = _ladder[skill]!;
    while (true) {
      final step = lad.step;
      if (step == 0) return;
      if (step == 1) {
        final cands = [for (final q in ctx.questions[skill] ?? const <PlanItem>[]) if (itemB(q) < lastB) q];
        final got = closest(ctx, cands, prm.easyP, used, ctx.qp);
        if (got != null) {
          pending = _pick(got.$1, 'question', 'ladder', 'ladder: easier item', got.$2, ctx);
          return;
        }
        lad.step = 2;
        continue;
      }
      if (step == 2) {
        final cands = [for (final q in ctx.questions[skill] ?? const <PlanItem>[]) if (itemB(q) <= lastB) q];
        final got = closest(ctx, cands, prm.easyP, used, ctx.qp);
        if (got != null) {
          pending = _pick(got.$1, 'question', 'ladder', 'ladder: hint', got.$2, ctx, hint: true);
          return;
        }
        lad.step = 3;
        continue;
      }
      if (step == 3) {
        pending = _viewPick('we:$skill', 'worked_example', skill, 'ladder', 'ladder: worked example', ctx);
        return;
      }
      if (step == 4) {
        if (prm.videos) {
          pending = _viewPick('video:$skill', 'video', skill, 'ladder', 'ladder: video', ctx);
          return;
        }
        lad.step = 5;
        continue;
      }
      // step 5: the skill rests today
      ctx.resting.add(skill);
      log.add(LogEntry(item: null, kind: 'rest', skill: skill));
      lad.step = 0;
      return;
    }
  }

  /// Skips the current worked-example rung (no content): goes on to the next rung.
  void skipView(Pick pk) {
    if (pk.kind == 'worked_example' || pk.kind == 'video') {
      final lad = _ladder.putIfAbsent(pk.skill!, _Ladder.new);
      lad.step = pk.kind == 'worked_example' ? 4 : 5;
      _planLadder(pk.skill!, 0.0);
    }
  }

  Pick? _safePick() {
    final k = ctx.params.safeAfterMisses;
    final answered = [...carry, for (final e in log) if (e.correct != null) e.correct!];
    if (answered.length < k || answered.sublist(answered.length - k).any((c) => c)) return null;
    List<Object?>? bestKey;
    (PlanItem, String, double)? best;
    for (final cid in ctx.dueCards()) {
      if (used.contains(cid) || ctx.items[cid] == null) continue;
      final p = cardP(ctx.cards[cid]!, ctx.today, ctx.fsrs);
      final key = [-rnd(p, 12), cid];
      if (bestKey == null || compareKeys(key, bestKey) < 0) {
        bestKey = key;
        best = (ctx.items[cid]!, 'card', p);
      }
    }
    for (final s in ctx.skillIds) {
      if (ctx.resting.contains(s) || ctx.levelOfSkill(s) == SkillLevel.newSkill) continue;
      for (final q in ctx.questions[s] ?? const <PlanItem>[]) {
        if (used.contains(q.id)) continue;
        final p = ctx.qp(q);
        final key = [-rnd(p, 12), q.id];
        if (bestKey == null || compareKeys(key, bestKey) < 0) {
          bestKey = key;
          best = (q, 'question', p);
        }
      }
    }
    if (best == null) return null;
    return _pick(best.$1, best.$2, 'safe', 'safe item after 2 misses', best.$3, ctx)..safe = true;
  }

  // -- results ----------------------------------------------------------------
  Feedback record(Pick pick,
      {bool? correct, int timeMs = 0, bool hintUsed = false, String source = 'plan', String? chosen}) {
    final prm = ctx.params;
    final kind = pick.kind;
    var spent = timeMs / 1000.0;
    if (kind == 'question' || kind == 'card') {
      spent += prm.overheadS;
    } else if (kind == 'worked_example') {
      spent = math.max(spent, prm.workedExampleS);
    } else if (kind == 'key_idea') {
      spent = math.max(spent, prm.keyIdeaS);
    } else if (kind == 'video') {
      spent = math.max(spent, prm.videoS);
    }
    elapsed += spent;
    if (pick.group != 'ladder' && pick.group != 'safe') blockSpent += spent;
    final fb = Feedback();
    final skill = pick.skill;
    if (kind == 'question' || kind == 'card') {
      used.add(pick.item);
      ctx.itemLastSeen[pick.item] = ctx.today;
      if (groupCounts.containsKey(pick.group)) groupCounts[pick.group] = groupCounts[pick.group]! + 1;
      if (skill != null) skillPicks[skill] = (skillPicks[skill] ?? 0) + 1;
    }
    log.add(LogEntry(
      item: pick.item,
      kind: kind,
      skill: skill,
      group: pick.group,
      reason: pick.reason,
      p: pick.p,
      correct: (kind == 'question' || kind == 'card') ? correct : null,
      hint: hintUsed,
      safe: pick.safe,
      timeMs: timeMs,
    ));
    final it = ctx.items[pick.item];
    if (kind == 'question' && it != null && skill != null) {
      final r = ctx.states[skill];
      final th = r?.theta ?? 0.0, n = r?.n ?? 0.0;
      double bUsed, score;
      if (pick.hint) {
        bUsed = itemB(it) - prm.hintB;
        score = correct == true ? 1.0 : 0.0;
      } else {
        bUsed = itemB(it);
        score = answerScore(correct: correct == true, hintUsed: hintUsed);
      }
      final u = eloUpdate(theta: th, n: n, b: bUsed, score: score, weight: sourceWeight(source));
      ctx.states[skill] = SkillRating(theta: u.theta, n: u.n, lastDay: ctx.today);
      if (correct != true) {
        fb.explain = explanationFor(it, chosen);
        fb.pulled = _pullSkillCards(skill);
      }
      _ladderAfter(skill, correct == true, it);
      ctx.speed = speedUpdate(ctx.speed, timeMs, it.expectedTimeS);
    } else if (kind == 'card' && it != null) {
      final level = levelOf(ctx.states[skill]);
      final g = gradeFromAnswer(
          correct: correct == true, hintUsed: false, timeMs: timeMs, expectedTimeS: it.expectedTimeS, level: level);
      // Again: due today, but never twice in one session ([used]): it comes back in the NEXT session (a "bit more"
      // the same day, or tomorrow's plan). Advisor 17 Dec. Hard / Good / Easy: bac cap + spread (3.2), hashed on
      // the card's text id like Python's str(card_id).
      final res = ctx.fsrs.review(ctx.cards[pick.item], g, ctx.today);
      var card = res.card;
      if (res.interval > 0 && ctx.bacDay != null) {
        final due = bacCapDueKey(ctx.cardKey(pick.item), card.due, ctx.today, ctx.bacDay);
        if (due != card.due) card = card.copyWith(due: due);
      }
      ctx.cards[pick.item] = card;
      ctx.speed = speedUpdate(ctx.speed, timeMs, it.expectedTimeS);
    } else if (kind == 'worked_example' || kind == 'video') {
      skipView(pick);
    }
    return fb;
  }

  List<String> _pullSkillCards(String skill) {
    final changed = <String>[];
    final ids = ctx.cards.keys.toList()..sort();
    for (final c in ids) {
      final card = ctx.cards[c]!;
      if (ctx.items[c]?.skill == skill && card.due > ctx.today + 1) {
        ctx.cards[c] = card.copyWith(due: ctx.today + 1);
        changed.add(c);
      }
    }
    return changed;
  }

  void _ladderAfter(String skill, bool correct, PlanItem item) {
    final lad = _ladder.putIfAbsent(skill, _Ladder.new);
    if (correct) {
      lad.misses = 0;
      lad.step = 0;
      return;
    }
    lad.misses++;
    if (lad.step > 0) {
      lad.step++;
    } else if (lad.misses >= ctx.params.ladderMisses) {
      lad.step = 1;
    }
    if (lad.step > 0) _planLadder(skill, itemB(item));
  }

  /// Spec 15: a ladder is open, a skill rested, or 2 of the last 3 answers were misses.
  bool struggling() {
    if (_ladder.values.any((l) => l.step > 0) || log.any((e) => e.kind == 'rest')) return true;
    final ans = [for (final e in log) if (e.correct != null) e.correct!];
    final last = ans.length > 3 ? ans.sublist(ans.length - 3) : ans;
    return last.where((c) => !c).length >= 2;
  }

  /// Skills that rested in this session (ladder end).
  List<String> get rested => [for (final e in log) if (e.kind == 'rest' && e.skill != null) e.skill!];
}
