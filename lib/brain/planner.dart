// Brain V1 stage 2: daily planner, a day across subjects, personal Daily 5, solo game order (spec sections 10, 12, 13).
// Pure Dart port of tools/brain/brain_plan.py. Vectors: tools/brain/vectors/{planner,daily5,day}.json.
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
  const PlanHistory({this.day, required this.doneS, this.quit = false, this.short = false, this.newCards});
  final int? day;
  final double doneS;
  final bool quit;
  final bool short;

  /// New cards learned that day ("new"; null on old entries: they never open the safety valve).
  final int? newCards;

  Map<String, Object?> toJson() =>
      {'day': day, 'done_s': doneS, 'quit': quit, 'short': short, if (newCards != null) 'new': newCards};
  factory PlanHistory.fromJson(Map<String, dynamic> j) => PlanHistory(
        day: (j['day'] as num?)?.toInt(),
        doneS: (j['done_s'] as num).toDouble(),
        quit: j['quit'] as bool? ?? false,
        short: j['short'] as bool? ?? false,
        newCards: (j['new'] as num?)?.toInt(),
      );
}

/// Advisor 17 Dec (evening): the last 2 weeks (from bac day - 14) = bac mode.
const int bacModeDays = 14;

/// Due reviews take at most 0.40 x B ...
const double reviewShareNormal = 0.40;

/// ... 0.50 x B when more than 10 cards are due.
const double reviewShareMany = 0.50;
const int reviewManyDue = 10;

/// Backlog safety valve: 0 new cards on the last 3 study days -> 1 new card per plan.
const int valveDays = 3;

/// A full-day plan of 30 minutes or more has 2 focus modules.
const int twoFocusMinutes = 30;

/// A stream module without an official coefficient: weight 1 (never 0).
const double defaultCoef = 1.0;

/// Bac mode = bac day - 14 <= today <= bac day: reviews + Daily 5 + optional past-paper practice, no new cards.
bool inBacMode(int today, int? bacDay) => bacDay != null && bacDay - bacModeDays <= today && today <= bacDay;

double reviewShare(int dueCount) => dueCount > reviewManyDue ? reviewShareMany : reviewShareNormal;

/// The student learned 0 new cards on each of the last 3 study days (an entry without "new" does not count).
bool valveOpen(List<PlanHistory> history) {
  if (history.length < valveDays) return false;
  return history.sublist(history.length - valveDays).every((h) => (h.newCards ?? 1) == 0);
}

/// New cards for a learn block: max(2, minutes ~/ 3) (over 2 focus modules: max(2, minutes ~/ 6)); none while the due
/// reviews do not fit (backlog first), except 1 when the safety valve is open.
int newCardCount(int minutes, bool backlog, List<PlanHistory> history, [PlanParams params = planParams, int split = 1]) {
  if (backlog) return valveOpen(history) ? 1 : 0;
  return math.max(params.newCardsMin, minutes ~/ (3 * split));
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
  const BacLine({required this.weeks, required this.estimate, this.bacMode = false});
  final int weeks;
  final bool estimate;

  /// Bac mode (the last 2 weeks): a calm line with NO number (key 'bac_mode'); [weeks] is then 0 and unused.
  final bool bacMode;
  String get key => bacMode ? 'bac_mode' : 'bac_weeks';
  Map<String, Object?> toJson() =>
      bacMode ? {'key': 'bac_mode', 'estimate': estimate} : {'key': 'bac_weeks', 'weeks': weeks, 'estimate': estimate};
  factory BacLine.fromJson(Map<String, dynamic> j) => BacLine(
      weeks: (j['weeks'] as num?)?.toInt() ?? 0,
      estimate: j['estimate'] as bool? ?? true,
      bacMode: j['key'] == 'bac_mode');
}

/// Spec 10.6: the plan card's calm bac line, in weeks. Null when hidden or past. In bac mode: a calm line with no
/// number (no countdown pressure, advisor 17 Dec evening); still hideable.
BacLine? bacLine(int today, int? bacDay, {bool isEstimate = true, bool hide = false}) {
  if (hide || bacDay == null || bacDay < today) return null;
  if (inBacMode(today, bacDay)) return BacLine(weeks: 0, estimate: isEstimate, bacMode: true);
  return BacLine(weeks: roundHalfUp((bacDay - today) / 7.0), estimate: isEstimate);
}

class DailyPlan {
  const DailyPlan(
      {required this.minutes,
      required this.short,
      required this.finishS,
      required this.blocks,
      this.bac,
      this.bacMode = false});
  final int minutes;
  final bool short;
  final double finishS;
  final List<PlanBlock> blocks;
  final BacLine? bac;
  final bool bacMode;

  Map<String, Object?> toJson() => {
        'minutes': minutes,
        'short': short,
        'finish_s': finishS,
        'blocks': [for (final b in blocks) b.toJson()],
        'bac': bac?.toJson(),
        if (bacMode) 'bac_mode': true,
      };

  factory DailyPlan.fromJson(Map<String, dynamic> j) => DailyPlan(
        minutes: (j['minutes'] as num).toInt(),
        short: j['short'] as bool? ?? false,
        finishS: (j['finish_s'] as num).toDouble(),
        blocks: [for (final b in (j['blocks'] as List? ?? const [])) PlanBlock.fromJson((b as Map).cast<String, dynamic>())],
        bac: j['bac'] == null ? null : BacLine.fromJson((j['bac'] as Map).cast<String, dynamic>()),
        bacMode: j['bac_mode'] as bool? ?? false,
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
  bool longer = false,
}) {
  final prm = ctx.params;
  // longer: the student tapped "Make it longer" today: the chosen minutes, no short plan (10.3).
  final (minutes, short) = planMinutes(chosenMinutes, longer ? const [] : history, prm);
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
  final bacMode = inBacMode(ctx.today, ctx.bacDay);
  final due = ctx.dueCards();
  var dueEst = 0.0;
  for (final c in due) {
    final it = ctx.items[c];
    if (it != null) dueEst += estSeconds(it, ctx.speed, prm);
  }
  final rev = math.min(math.min(dueEst, reviewShare(due.length) * bb), math.max(0.0, bb - usedS));
  final backlog = dueEst > rev + 1e-9;
  if (rev > 0) {
    // backlog: most forgotten x bac weight first (advisor 17 Dec, evening)
    blocks.add(PlanBlock(kind: 'review', budgetS: rnd(rev, 3), due: due.length, order: backlog ? 'forgotten' : null));
    usedS += rev;
  }
  final s = bacMode ? null : ctx.learnSkill();
  if (s != null) {
    final learn = math.min(0.30 * bb, math.max(0.0, bb - usedS));
    if (learn >= 60) {
      // no new cards while the due reviews do not fit in today's review block (backlog first, safety valve)
      final k = newCardCount(minutes, backlog, history, prm);
      blocks.add(PlanBlock(
          kind: 'learn', budgetS: rnd(learn, 3), skill: s, newCards: [for (final c in ctx.newCards(s).take(k)) c.id]));
      usedS += learn;
    }
  }
  final rest = bb - usedS;
  if (rest >= 60) {
    blocks.add(PlanBlock(kind: 'practice', budgetS: rnd(rest, 3), optional: true, promise: promise, pastPaper: bacMode));
  }
  return DailyPlan(
    minutes: minutes,
    short: short,
    finishS: bb,
    blocks: blocks,
    bac: bacLine(ctx.today, ctx.bacDay, isEstimate: bacIsEstimate, hide: hideBac),
    bacMode: bacMode,
  );
}

/// Spec 10.3 (advisor 17 Dec): a short plan may show ONE optional, dismissable "Make it longer" tap, at most once
/// per 7 days (shown = tapped or dismissed: the phone stores that day). Never any wording about stopping early.
bool longerOffer(int today, bool short, int? lastOfferDay) => short && (lastOfferDay == null || today - lastOfferDay >= 7);

/// Spec 10.4 (advisor 17 Dec): 'done', or 'done_calm' on a bad day (at least 5 answers today and under 75 % right,
/// the session ended in a struggle, or a skill rested today). [answersToday]: right / wrong of all today's sessions.
/// The texts live in lib/features/brain/brain_strings.dart. Never a score, a number, guilt or a comparison.
String doneLine(List<bool> answersToday, {bool struggling = false, bool restedToday = false}) {
  final n = answersToday.length;
  final right = answersToday.where((a) => a).length;
  final bad = (n >= 5 && right < 0.75 * n) || struggling || restedToday;
  return bad ? 'done_calm' : 'done';
}

/// "A bit more" (spec 10.5): 5 minutes, at most 2 per day, only when the student taps it.
bool extraAllowed(int extrasToday, [PlanParams params = planParams]) => extrasToday < params.extraMaxPerDay;

(List<PlanBlock>, double) extraBlocks([PlanParams params = planParams]) {
  final s = (params.extraMinutes * 60).toDouble();
  return ([PlanBlock(kind: 'mixed', budgetS: s)], s);
}

// ---------------------------------------------------------------------------
// A day across subjects (spec 10.7, advisor 17 Dec)
// ---------------------------------------------------------------------------

const double dayWeakBonus = 0.5; // need x (1 + 0.5 x min(1, (weak + ready) / 5) + ...)
const int dayWeakFull = 5;
const double dayDueBonus = 0.25; // ... + 0.25 x min(1, due cards / 10))
const int dayDueFull = 10;

/// Focus credit is balanced over the student's last 14 PLANS (study days, not calendar days).
const int dayWindow = 14;

/// Spec 10.7: the prior for a module without 3 rated skills = the mean theta of the rated skills (n >= 2) of all
/// the stream's modules (at least 3 of them), else 0.
double streamPrior(Iterable<Map<String, SkillRating>> moduleStates) {
  final th = [
    for (final st in moduleStates)
      for (final v in st.values)
        if (v.n >= 2) v.theta,
  ];
  if (th.length < 3) return 0.0;
  var sum = 0.0;
  for (final t in th) {
    sum += t;
  }
  return sum / th.length;
}

/// One module of the stream: (module id, subject key, coefficient share).
typedef StreamModule = ({int module, String subject, double coef});

/// app_config.bac_subjects (the OFFICIAL stream data: {stream: [{key, modules, coef}]}) -> the stream's modules in
/// stream order. A subject with k modules gives each coef / k (physics + chemistry = one bac subject).
List<StreamModule> streamModules(Map<String, dynamic> bacSubjects, String stream) {
  final out = <StreamModule>[];
  for (final sub in (bacSubjects[stream] as List? ?? const [])) {
    final m = (sub as Map).cast<String, dynamic>();
    final mods = [for (final x in (m['modules'] as List? ?? const [])) (x as num).toInt()];
    final coef = _coefOf(m['coef']);
    for (final id in mods) {
      out.add((module: id, subject: m['key'] as String, coef: coef / mods.length));
    }
  }
  return out;
}

/// The full day's modules (advisor 17 Dec, evening): the official ones ([streamModules]) in stream order, then every
/// other module of the student's stream with weight [defaultCoef] (1, never 0, so no subject vanishes until its official
/// coefficient is in). A module without an official subject is its own subject, key "m<id>".
List<StreamModule> dayModules(Map<String, dynamic> bacSubjects, String stream, [Iterable<int> streamModuleIds = const []]) {
  final out = streamModules(bacSubjects, stream);
  final have = {for (final m in out) m.module};
  for (final m in streamModuleIds) {
    if (have.add(m)) out.add((module: m, subject: 'm$m', coef: defaultCoef));
  }
  return out;
}

/// [(subject key, coef)] in stream order, for placementAllocate (spec 11).
List<(String, double)> subjectCoefs(Map<String, dynamic> bacSubjects, String stream) => [
      for (final sub in (bacSubjects[stream] as List? ?? const [])) ((sub as Map)['key'] as String, _coefOf(sub['coef'])),
    ];

/// Python float(coef or 1): a missing or zero coefficient counts 1.
double _coefOf(Object? v) => (v is num && v != 0) ? v.toDouble() : 1.0;

/// How much today's plan wants this module: coef x (1 + 0.5 min(1, (weak + ready) / 5) + 0.25 min(1, due / 10)).
/// 0 when the module has no work.
double moduleNeed(PlanCtx ctx, double coef) {
  final weak = ctx.weakSkills().length, ready = ctx.readySkills().length, due = ctx.dueCards().length;
  if (weak == 0 && ready == 0 && due == 0 && ctx.learnSkill() == null) return 0.0;
  return coef *
      (1.0 +
          dayWeakBonus * math.min(1.0, (weak + ready) / dayWeakFull) +
          dayDueBonus * math.min(1.0, due / dayDueFull));
}

/// One module of a day plan: its id (text: the vectors use 'm1'; the app uses the module id), today's context, coef.
typedef DayModule = ({String module, PlanCtx ctx, double coef});

/// The day's focus module (learn + practice). [focusS]: focus credit of the last 14 plans per module. Target share
/// = need / sum(need); focus = the largest share x (sum credit + finishS) - credit; ties: stream order. Null when
/// no module has work.
String? chooseFocus(List<DayModule> mods, Map<String, double> focusS, double finishS, {Set<String> exclude = const {}}) {
  final needs = [
    for (final m in mods)
      if (!exclude.contains(m.module)) (m.module, moduleNeed(m.ctx, m.coef)),
  ];
  var total = 0.0;
  for (final n in needs) {
    total += n.$2;
  }
  if (total <= 0) return null;
  var pool = finishS;
  for (final m in mods) {
    pool += focusS[m.module] ?? 0.0;
  }
  String? best;
  List<Object?>? bestKey;
  for (var i = 0; i < needs.length; i++) {
    final (m, n) = needs[i];
    if (n <= 0) continue;
    final key = [-rnd(n / total * pool - (focusS[m] ?? 0.0), 6), i];
    if (bestKey == null || compareKeys(key, bestKey) < 0) {
      best = m;
      bestKey = key;
    }
  }
  return best;
}

class DaySegment {
  const DaySegment({required this.module, required this.blocks, this.focus = false});
  final String module;
  final List<PlanBlock> blocks;
  final bool focus;

  Map<String, Object?> toJson() => {
        'module': module,
        'blocks': [for (final b in blocks) b.toJson()],
        if (focus) 'focus': true,
      };

  factory DaySegment.fromJson(Map<String, dynamic> j) => DaySegment(
        module: j['module'] as String,
        blocks: [for (final b in (j['blocks'] as List? ?? const [])) PlanBlock.fromJson((b as Map).cast<String, dynamic>())],
        focus: j['focus'] as bool? ?? false,
      );
}

class DayPlan {
  const DayPlan(
      {required this.minutes,
      required this.short,
      required this.finishS,
      this.focus,
      this.focus2,
      required this.segments,
      this.bacMode = false});
  final int minutes;
  final bool short;
  final double finishS;
  final String? focus;

  /// The second focus module (plans of 30 minutes or more, advisor 17 Dec evening).
  final String? focus2;
  final List<DaySegment> segments;
  final bool bacMode;

  Map<String, Object?> toJson() => {
        'minutes': minutes,
        'short': short,
        'finish_s': finishS,
        'focus': focus,
        'segments': [for (final s in segments) s.toJson()],
        if (focus2 != null) 'focus2': focus2,
        if (bacMode) 'bac_mode': true,
      };

  factory DayPlan.fromJson(Map<String, dynamic> j) => DayPlan(
        minutes: (j['minutes'] as num).toInt(),
        short: j['short'] as bool? ?? false,
        finishS: (j['finish_s'] as num).toDouble(),
        focus: j['focus'] as String?,
        focus2: j['focus2'] as String?,
        segments: [
          for (final s in (j['segments'] as List? ?? const [])) DaySegment.fromJson((s as Map).cast<String, dynamic>()),
        ],
        bacMode: j['bac_mode'] as bool? ?? false,
      );
}

/// The day's focus credit (spec 10.7): the finish line split over the plan's focus modules: {module: seconds}.
Map<String, double> focusCredit(DayPlan plan) {
  final fs = [if (plan.focus != null) plan.focus!, if (plan.focus2 != null) plan.focus2!];
  return {for (final f in fs) f: plan.finishS / fs.length};
}

/// Spec 10.7: one plan across the stream's modules ([mods] in stream order). [daily5]: (module, item id) of the
/// personal stream Daily 5, easiest first. Segments run in order, each a [PlanSession] of its module ([daySession]):
/// Daily 5 items (grouped by module, first appearance), due reviews of EVERY module (0.40 x B together, 0.50 when more
/// than 10 are due; shared by due time), then the focus module's learn + practice (2 focus modules when the plan is 30
/// minutes or more; bac mode: no learn block, past-paper practice).
DayPlan buildDayPlan(
  List<DayModule> mods, {
  int chosenMinutes = defaultMinutes,
  List<PlanHistory> history = const [],
  List<(String, String)>? daily5,
  bool daily5Done = false,
  Map<String, double> focusS = const {},
  String? promise,
  bool longer = false,
  PlanParams params = planParams,
}) {
  final (minutes, short) = planMinutes(chosenMinutes, longer ? const [] : history, params);
  final bb = (minutes * 60).toDouble();
  final ctxs = {for (final m in mods) m.module: m.ctx};
  final segs = <DaySegment>[];
  var usedS = 0.0;
  double estOf(String m, String id) {
    final it = ctxs[m]?.items[id];
    return it == null ? 0.0 : estSeconds(it, ctxs[m]!.speed, params);
  }

  if (daily5 != null && daily5.isNotEmpty && !daily5Done) {
    var estAll = 0.0;
    for (final (m, i) in daily5) {
      estAll += estOf(m, i);
    }
    final scale = estAll > 0 ? math.min(1.0, 0.5 * bb / estAll) : 1.0;
    final order = <String>[];
    for (final (m, _) in daily5) {
      if (!order.contains(m)) order.add(m);
    }
    for (final m in order) {
      final ids = [for (final (mm, i) in daily5) if (mm == m) i];
      var est = 0.0;
      for (final i in ids) {
        est += estOf(m, i);
      }
      segs.add(DaySegment(module: m, blocks: [PlanBlock(kind: 'daily5', budgetS: rnd(est * scale, 3), items: ids)]));
      usedS += est * scale;
    }
  }
  final first = mods.isEmpty ? null : mods.first.ctx;
  final bacMode = first != null && inBacMode(first.today, first.bacDay);
  final dueEst = <String, double>{};
  var dueN = 0;
  for (final m in mods) {
    var e = 0.0;
    final dc = m.ctx.dueCards();
    for (final c in dc) {
      e += estOf(m.module, c);
    }
    if (e > 0) dueEst[m.module] = e;
    dueN += dc.length;
  }
  var tot = 0.0;
  for (final e in dueEst.values) {
    tot += e;
  }
  final rev = math.min(math.min(tot, reviewShare(dueN) * bb), math.max(0.0, bb - usedS));
  final backlog = tot > rev + 1e-9;
  if (rev > 0) {
    for (final m in mods) {
      final e = dueEst[m.module];
      if (e == null) continue;
      // rounded DOWN to 3 decimals so the review blocks together never exceed the review share x B
      segs.add(DaySegment(module: m.module, blocks: [
        PlanBlock(
            kind: 'review',
            budgetS: (rev * e / tot * 1000).floorToDouble() / 1000,
            due: m.ctx.dueCards().length,
            order: backlog ? 'forgotten' : null),
      ]));
    }
    usedS += rev;
  }
  // 1 focus module; 2 when the plan is 30 minutes or more (advisor 17 Dec, evening). Each of 2 gets half the focus
  // credit (B / 2), half the learn share (0.15 x B) and half of the rest as optional practice.
  final nFocus = minutes >= twoFocusMinutes ? 2 : 1;
  final fs = Map<String, double>.of(focusS);
  final focuses = <String>[];
  for (var i = 0; i < nFocus; i++) {
    final f = chooseFocus(mods, fs, bb / nFocus, exclude: focuses.toSet());
    if (f == null) break;
    focuses.add(f);
    fs[f] = (fs[f] ?? 0.0) + bb / nFocus;
  }
  final learned = <(String, List<PlanBlock>)>[];
  for (var i = 0; i < focuses.length; i++) {
    final f = focuses[i];
    final ctx = ctxs[f]!;
    final blocks = <PlanBlock>[];
    final s = bacMode ? null : ctx.learnSkill();
    if (s != null) {
      final learn = math.min(0.30 * bb / focuses.length, math.max(0.0, bb - usedS));
      if (learn >= 60) {
        // no new cards while the stream's due reviews do not fit (backlog first; safety valve: 1 card)
        var k = newCardCount(minutes, backlog, history, params, focuses.length);
        if (backlog && i > 0) k = 0; // the valve gives ONE new card per plan, to the first focus module
        blocks.add(PlanBlock(
            kind: 'learn', budgetS: rnd(learn, 3), skill: s, newCards: [for (final c in ctx.newCards(s).take(k)) c.id]));
        usedS += learn;
      }
    }
    learned.add((f, blocks));
  }
  final rest = bb - usedS;
  for (var i = 0; i < learned.length; i++) {
    final (f, blocks) = learned[i];
    final ctx = ctxs[f]!;
    final n = learned.length;
    final part = i < n - 1 ? rest / n : rest - rest / n * (n - 1);
    if (part >= 60) {
      blocks.add(PlanBlock(
          kind: 'practice',
          budgetS: rnd(part, 3),
          optional: true,
          promise: promise != null && ctx.skillInfo.containsKey(promise) ? promise : null,
          pastPaper: bacMode));
    }
    if (blocks.isNotEmpty) segs.add(DaySegment(module: f, blocks: blocks, focus: true));
  }
  return DayPlan(
      minutes: minutes,
      short: short,
      finishS: bb,
      focus: focuses.isEmpty ? null : focuses.first,
      focus2: focuses.length > 1 ? focuses[1] : null,
      segments: segs,
      bacMode: bacMode);
}

/// A [PlanSession] for one segment of the day plan, with the day's time left as its finish line. The LAST segment's
/// last block gets all the time left. [carry]: the day's last answers so far (safe item across segments, 9.7).
PlanSession daySession(PlanCtx ctx, DaySegment segment, double elapsedS, double finishS,
    {bool last = false, List<bool> carry = const []}) {
  final left = math.max(0.0, finishS - elapsedS);
  final blocks = List<PlanBlock>.of(segment.blocks);
  if (last && blocks.isNotEmpty) {
    var other = 0.0;
    for (final b in blocks.take(blocks.length - 1)) {
      other += b.budgetS;
    }
    final b = blocks.last;
    blocks[blocks.length - 1] = PlanBlock(
        kind: b.kind,
        budgetS: rnd(math.max(b.budgetS, left - other), 3),
        items: b.items,
        skill: b.skill,
        newCards: b.newCards,
        due: b.due,
        optional: b.optional,
        promise: b.promise,
        order: b.order,
        pastPaper: b.pastPaper);
  }
  final k = ctx.params.safeAfterMisses;
  return PlanSession(ctx, blocks, left, carry: carry.length > k ? carry.sublist(carry.length - k) : carry);
}
