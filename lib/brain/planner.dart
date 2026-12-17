// Brain V1 stage 2: daily planner, personal Daily 5, solo game order (spec sections 10, 12, 13).
// Pure Dart port of tools/brain/brain_plan.py. Vectors: tools/brain/vectors/{planner,daily5}.json.
import 'dart:math' as math;

import 'elo.dart';
import 'fsrs.dart' show roundHalfUp;
import 'plan_core.dart';

// ---------------------------------------------------------------------------
// Daily 5 (spec 12) and solo game order (spec 13)
// ---------------------------------------------------------------------------

/// Picks [n] of the day's candidates (normally 15). Returns ids, easiest first.
/// Candidates under [minP] are never picked; their slots go to [fill] (own due reviews, then weak questions).
List<String> daily5Select(
  List<PlanItem> candidates,
  Map<String, SkillRating> states,
  int today, {
  Iterable<String> weak = const [],
  Map<String, double> bacW = const {},
  int n = 5,
  int maxPerSkill = 2,
  double? target,
  double prior = 0.0,
  double? minP,
  List<({String id, String kind, double p})> fill = const [],
}) {
  final t = target ?? planParams.targetP;
  final mp = minP ?? planParams.daily5MinP;
  final weakSet = weak.toSet();
  final scored = <(List<Object?>, String, String?, double)>[];
  for (final c in candidates) {
    final s = c.skill;
    final p = s != null ? questionP(c, states, prior) : pSuccess(prior, itemB(c));
    if (p < mp) continue;
    final bonus = (weakSet.contains(s) ? 0.05 : 0.0) + (s != null ? 0.03 * math.min(1.0, (bacW[s] ?? 0.0) / 2.0) : 0.0);
    scored.add(([rnd((p - t).abs() - bonus, 12), hash31('${c.id}|$today'), c.id], c.id, s, p));
  }
  scored.sort((a, b) => compareKeys(a.$1, b.$1));
  final chosen = <(double, String)>[];
  final per = <String, int>{};
  for (final x in scored) {
    if (chosen.length == n) break;
    final s = x.$3;
    if (s != null && (per[s] ?? 0) >= maxPerSkill) continue;
    chosen.add((x.$4, x.$2));
    if (s != null) per[s] = (per[s] ?? 0) + 1;
  }
  if (chosen.length < n) {
    final have = {for (final c in chosen) c.$2};
    for (final x in scored) {
      if (chosen.length == n) break;
      if (!have.contains(x.$2)) {
        chosen.add((x.$4, x.$2));
        have.add(x.$2);
      }
    }
  }
  final have = {for (final c in chosen) c.$2};
  for (final f in fill) {
    if (chosen.length == n) break;
    if (!have.contains(f.id)) {
      chosen.add((f.p, f.id));
      have.add(f.id);
    }
  }
  chosen.sort((a, b) => compareKeys([-rnd(a.$1, 12), a.$2], [-rnd(b.$1, 12), b.$2]));
  return [for (final c in chosen) c.$2];
}

/// Brain off / old logic: the file's first n (the shared Daily 5).
List<String> daily5Fallback(List<PlanItem> candidates, [int n = 5]) => [for (final c in candidates.take(n)) c.id];

/// Solo levels: the pool ordered by closeness to 85 % for this student, then id.
List<String> orderGamePool(List<PlanItem> pool, Map<String, SkillRating> states, {double? target, double prior = 0.0}) {
  final t = target ?? planParams.targetP;
  final keyed = [for (final c in pool) ([rnd((questionP(c, states, prior) - t).abs(), 12), c.id], c.id)];
  keyed.sort((a, b) => compareKeys(a.$1, b.$1));
  return [for (final k in keyed) k.$2];
}

// ---------------------------------------------------------------------------
// Daily planner (spec 10)
// ---------------------------------------------------------------------------

class PlanHistory {
  const PlanHistory({this.day, required this.doneS, this.quit = false, this.short = false});
  final int? day;
  final double doneS;
  final bool quit;
  final bool short;

  Map<String, Object?> toJson() => {'day': day, 'done_s': doneS, 'quit': quit, 'short': short};
  factory PlanHistory.fromJson(Map<String, dynamic> j) => PlanHistory(
        day: (j['day'] as num?)?.toInt(),
        doneS: (j['done_s'] as num).toDouble(),
        quit: j['quit'] as bool? ?? false,
        short: j['short'] as bool? ?? false,
      );
}

/// Spec 10.3: chosen minutes, or a shorter plan after quits / short plans. Returns (minutes, short).
(int, bool) planMinutes(int chosen, List<PlanHistory> history, [PlanParams params = planParams]) {
  final c = minuteChoices.contains(chosen) ? chosen : defaultMinutes;
  final tail = history.length > 3 ? history.sublist(history.length - 3) : history;
  final last = [for (final h in tail) if (h.quit || h.short) h.doneS];
  if (last.length < 2) return (c, false);
  last.sort();
  final med = last[(last.length - 1) ~/ 2];
  if (med >= params.shortPlanFraction * c * 60) return (c, false);
  final m = math.max(5, 5 * roundHalfUp(med / 300.0));
  return (math.min(m, c), m < c);
}

class BacLine {
  const BacLine({required this.weeks, required this.estimate});
  final int weeks;
  final bool estimate;
  Map<String, Object?> toJson() => {'key': 'bac_weeks', 'weeks': weeks, 'estimate': estimate};
}

/// Spec 10.6: the plan card's calm bac line, in weeks. Null when hidden or past.
BacLine? bacLine(int today, int? bacDay, {bool isEstimate = true, bool hide = false}) {
  if (hide || bacDay == null || bacDay < today) return null;
  return BacLine(weeks: roundHalfUp((bacDay - today) / 7.0), estimate: isEstimate);
}

class DailyPlan {
  const DailyPlan({required this.minutes, required this.short, required this.finishS, required this.blocks, this.bac});
  final int minutes;
  final bool short;
  final double finishS;
  final List<PlanBlock> blocks;
  final BacLine? bac;

  Map<String, Object?> toJson() => {
        'minutes': minutes,
        'short': short,
        'finish_s': finishS,
        'blocks': [for (final b in blocks) b.toJson()],
        'bac': bac?.toJson(),
      };

  factory DailyPlan.fromJson(Map<String, dynamic> j) => DailyPlan(
        minutes: (j['minutes'] as num).toInt(),
        short: j['short'] as bool? ?? false,
        finishS: (j['finish_s'] as num).toDouble(),
        blocks: [for (final b in (j['blocks'] as List? ?? const [])) PlanBlock.fromJson((b as Map).cast<String, dynamic>())],
        bac: j['bac'] == null
            ? null
            : BacLine(
                weeks: ((j['bac'] as Map)['weeks'] as num).toInt(),
                estimate: (j['bac'] as Map)['estimate'] as bool? ?? true),
      );
}

/// Spec 10.1-10.5.
DailyPlan buildPlan(
  PlanCtx ctx, {
  int chosenMinutes = defaultMinutes,
  List<PlanHistory> history = const [],
  List<String>? daily5,
  bool daily5Done = false,
  bool bacIsEstimate = true,
  bool hideBac = false,
  String? promise,
}) {
  final prm = ctx.params;
  final (minutes, short) = planMinutes(chosenMinutes, history, prm);
  final bb = (minutes * 60).toDouble();
  final blocks = <PlanBlock>[];
  var usedS = 0.0;
  if (daily5 != null && daily5.isNotEmpty && !daily5Done) {
    var est = 0.0;
    for (final i in daily5) {
      final it = ctx.items[i];
      if (it != null) est += estSeconds(it, ctx.speed, prm);
    }
    est = math.min(est, 0.5 * bb);
    blocks.add(PlanBlock(kind: 'daily5', budgetS: rnd(est, 3), items: List.of(daily5)));
    usedS += est;
  }
  final due = ctx.dueCards();
  var dueEst = 0.0;
  for (final c in due) {
    final it = ctx.items[c];
    if (it != null) dueEst += estSeconds(it, ctx.speed, prm);
  }
  final rev = math.min(math.min(dueEst, 0.40 * bb), math.max(0.0, bb - usedS));
  if (rev > 0) {
    blocks.add(PlanBlock(kind: 'review', budgetS: rnd(rev, 3), due: due.length));
    usedS += rev;
  }
  final s = ctx.learnSkill();
  if (s != null) {
    final learn = math.min(0.30 * bb, math.max(0.0, bb - usedS));
    if (learn >= 60) {
      final k = math.max(prm.newCardsMin, minutes ~/ 3);
      blocks.add(PlanBlock(
          kind: 'learn', budgetS: rnd(learn, 3), skill: s, newCards: [for (final c in ctx.newCards(s).take(k)) c.id]));
      usedS += learn;
    }
  }
  final rest = bb - usedS;
  if (rest >= 60) {
    blocks.add(PlanBlock(kind: 'practice', budgetS: rnd(rest, 3), optional: true, promise: promise));
  }
  return DailyPlan(
    minutes: minutes,
    short: short,
    finishS: bb,
    blocks: blocks,
    bac: bacLine(ctx.today, ctx.bacDay, isEstimate: bacIsEstimate, hide: hideBac),
  );
}

/// "A bit more" (spec 10.5): 5 minutes, at most 2 per day, only when the student taps it.
bool extraAllowed(int extrasToday, [PlanParams params = planParams]) => extrasToday < params.extraMaxPerDay;

(List<PlanBlock>, double) extraBlocks([PlanParams params = planParams]) {
  final s = (params.extraMinutes * 60).toDouble();
  return ([PlanBlock(kind: 'mixed', budgetS: s)], s);
}
