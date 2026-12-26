import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/box_migration.dart' show brainDayOf;
import '../../brain/elo.dart';
import '../../brain/plan_core.dart';
import '../../brain/planner.dart';
import '../../brain/planner.dart' as planner show dayModules;
import '../../core/device/device_class.dart' show deviceLowEndProvider;
import '../../core/logging/logger.dart';
import '../catalog/catalog.dart' show catalogValueProvider;
import '../content/content_v2_study.dart' show contentV2StudyModuleProvider;
import '../db/app_database.dart';
import '../providers.dart' show appDatabaseProvider;
import '../../brain/skill_levels.dart' show SkillLevelName;
import 'brain_config.dart' show brainBacConfig, brainBacDayOf, brainClockProvider, brainEnabledProvider, brainSwitchProvider;
import 'brain_plan_data.dart';
import 'brain_providers.dart' show brainProvider;
import 'brain_service.dart';
import '../../core/device/data_saver.dart';

/// Brain V1 stage 2 (BRAIN_V1_SPEC.md 8-15): today's plan, built in the
/// background (compute) and kept for the day; a session's live context.
/// Everything is behind brainEnabledProvider: while it is off nothing here
/// runs and no screen changes.

/// Lite phones (<= ~3 GB RAM, core/device/device_class.dart): fewer
/// candidates per skill, and the plan is computed once a day only.
const liteQuestionsPerSkill = 8;

/// The plan the Home card shows (cached for the day in key_values).
/// Spec 10.7: one plan across the stream's subjects ([dayPlan]); [plan] is
/// its short view for the card (one review step, then the focus module's
/// learn + practice) and [moduleId] the day's focus module.
class TodayPlan {
  const TodayPlan({
    required this.day,
    required this.moduleId,
    required this.plan,
    this.dayPlan,
    this.extras = const [],
    this.learnSkill,
    this.learnTitle,
    required this.computedAtMs,
    this.weak = const {},
  });

  final int day;
  final int moduleId;
  final DailyPlan plan;

  /// The segments to run in order (null = a plan cached by an older build).
  final DayPlan? dayPlan;

  /// "A bit more" modules in order (the next focus with today's credit, at most 2).
  final List<int> extras;
  final String? learnSkill;

  /// {ar, fr, en} short title of the learn block's skill (null = unknown).
  final Object? learnTitle;
  final int computedAtMs;

  /// Module -> (weak + ready skills) x coefficient, for the brain Home order
  /// (stage 3a). Empty = a plan cached by an older build.
  final Map<int, double> weak;

  Map<String, Object?> toJson() => {
    'day': day,
    'module': moduleId,
    'plan': plan.toJson(),
    if (dayPlan != null) 'day_plan': dayPlan!.toJson(),
    'extras': extras,
    'learn_skill': learnSkill,
    'learn_title': learnTitle,
    'at': computedAtMs,
    if (weak.isNotEmpty) 'weak': {for (final e in weak.entries) '${e.key}': e.value},
  };

  static TodayPlan? fromJson(Object? v) {
    if (v is! Map) return null;
    try {
      return TodayPlan(
        day: (v['day'] as num).toInt(),
        moduleId: (v['module'] as num).toInt(),
        plan: DailyPlan.fromJson((v['plan'] as Map).cast<String, dynamic>()),
        dayPlan: v['day_plan'] is Map ? DayPlan.fromJson((v['day_plan'] as Map).cast<String, dynamic>()) : null,
        extras: [for (final e in (v['extras'] is List ? v['extras'] as List : const [])) (e as num).toInt()],
        learnSkill: v['learn_skill'] as String?,
        learnTitle: v['learn_title'],
        computedAtMs: (v['at'] as num?)?.toInt() ?? 0,
        weak: {
          if (v['weak'] is Map)
            for (final e in (v['weak'] as Map).entries)
              if (int.tryParse('${e.key}') case final int m when e.value is num) m: (e.value as num).toDouble(),
        },
      );
    } catch (_) {
      return null;
    }
  }
}

/// What the Home card needs: today's plan + the student's settings.
class PlanCardState {
  const PlanCardState({
    required this.plan,
    required this.chosenMinutes,
    required this.doneToday,
    required this.extrasToday,
    required this.placementOffer,
    required this.bacEstimate,
    this.longerOffer = false,
  });

  /// A short plan today and no "make it longer" offer this week yet.
  final bool longerOffer;

  final TodayPlan plan;
  final int chosenMinutes;
  final bool doneToday;
  final int extrasToday;

  /// The one gentle placement offer (until taken, skipped or dismissed).
  final bool placementOffer;
  final bool bacEstimate;
}

/// The background day plan (spec 10.7; plain JSON in and out: works on the
/// web too). input: mods [{module, coef, ctx}] in stream order, minutes,
/// history, longer, focus_s, promise.
Map<String, Object?> dayPlanInIsolate(Map<String, Object?> input) {
  final raw = [for (final m in input['mods'] as List) (m as Map).cast<String, Object?>()];
  // a module without 3 rated skills starts from the student's stream prior
  final prior = streamPrior([for (final m in raw) planStatesFromJson((m['ctx'] as Map).cast<String, Object?>())]);
  final mods = <DayModule>[
    for (final m in raw)
      (
        module: '${m['module']}',
        ctx: planCtxFromJson((m['ctx'] as Map).cast<String, Object?>(), priorFallback: prior),
        coef: (m['coef'] as num).toDouble(),
      ),
  ];
  final credit = {
    for (final e in ((input['focus_s'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toDouble(),
  };
  final day = buildDayPlan(
    mods,
    chosenMinutes: (input['minutes'] as num).toInt(),
    history: [for (final h in input['history'] as List) PlanHistory.fromJson((h as Map).cast<String, dynamic>())],
    focusS: credit,
    promise: input['promise'] as String?,
    longer: input['longer'] == true,
  );
  // "a bit more" (10.7): the next focus with today's credit added
  final extras = <String>[];
  final after = Map.of(credit);
  focusCredit(day).forEach((m, s) => after[m] = (after[m] ?? 0.0) + s);
  final (_, extraS) = extraBlocks();
  for (var i = 0; i < planParams.extraMaxPerDay; i++) {
    final f = chooseFocus(mods, after, extraS);
    if (f == null) break;
    extras.add(f);
    after[f] = (after[f] ?? 0.0) + extraS;
  }
  String? learn;
  for (final s in day.segments) {
    for (final b in s.blocks) {
      if (b.kind == 'learn') learn = b.skill;
    }
  }
  // the brain Home order (stage 3a): weak + ready skills x coefficient per module
  final weak = {
    for (final m in mods)
      if (m.ctx.weakSkills().length + m.ctx.readySkills().length > 0)
        m.module: m.coef * (m.ctx.weakSkills().length + m.ctx.readySkills().length),
  };
  return {'day': day.toJson(), 'learn': learn, 'extras': extras, 'weak': weak};
}

/// The card's short view of a day plan: one review step (all subjects), then
/// the focus module's blocks.
DailyPlan dayPlanSummary(DayPlan d, BacLine? bac) {
  var review = 0.0;
  var due = 0;
  final rest = <PlanBlock>[];
  for (final s in d.segments) {
    for (final b in s.blocks) {
      if (b.kind == 'review') {
        review += b.budgetS;
        due += b.due ?? 0;
      } else if (s.focus) {
        rest.add(b);
      }
    }
  }
  return DailyPlan(
    minutes: d.minutes,
    short: d.short,
    finishS: d.finishS,
    blocks: [if (review > 0) PlanBlock(kind: 'review', budgetS: rnd(review, 3), due: due), ...rest],
    bac: bac,
    bacMode: d.bacMode,
  );
}

/// The live inputs of one module for a session (main isolate).
class BrainRun {
  BrainRun({
    required this.data,
    required this.ctx,
    required this.ladder,
    required this.misconceptions,
    required this.state,
    required this.levelsBefore,
  });

  final BrainModuleData data;
  final PlanCtx ctx;
  final BrainLadder ladder;
  final Map<String, BrainMisconception> misconceptions;
  final BrainPlanState state;

  /// Skill levels when the session started (for the "you've got it" note).
  final Map<String, String> levelsBefore;

  int get moduleId => data.moduleId;
}

class BrainPlanService {
  BrainPlanService({
    required this.db,
    required this.brain,
    required this.cdn,
    required this.now,
    required this.lite,
    required this.config,
  });

  final AppDatabase db;
  final Brain brain;
  final BrainCdn cdn;
  final DateTime Function() now;
  final bool Function() lite;

  /// app_config with the brain's own bac settings on top (bac_date,
  /// bac_date_confirmed, bac_subjects: brainBacConfig) and me (bac_stream).
  final ({Map<String, dynamic> config, Map<String, dynamic> me}) Function() config;

  int get today => brainDayOf(now());

  /// The bac day (brain_config, else app_config; an estimate until confirmed), or null.
  ({int? day, bool estimate}) bacDay() => brainBacDayOf(config().config);

  String? get stream {
    final s = '${config().me['bac_stream'] ?? ''}'.trim();
    return s.isEmpty ? null : s.toUpperCase();
  }

  /// The V2 modules stored on this phone (bac subjects with a brain folder).
  Future<List<int>> storedModules() async {
    final raw = await getJson(db, 'cv2:modules');
    final mods = raw is Map && raw['modules'] is Map ? (raw['modules'] as Map).keys : const <Object?>[];
    return [
      for (final k in mods)
        if (int.tryParse('$k') case final int id when brainSubjectOf(id) != null) id,
    ];
  }

  /// The day's modules in stream order with their coefficient share (spec
  /// 10.7, 18.4): the OFFICIAL bac_subjects of the student's stream (brain_config,
  /// else app_config) stored on this phone, then every other stored module
  /// with weight 1 (never 0: no subject vanishes before its official number).
  Future<List<({int module, double coef})>> dayModules() async {
    final stored = await storedModules();
    final c = config();
    final s = '${c.me['bac_stream'] ?? ''}'.trim().toLowerCase();
    final all = c.config['bac_subjects'];
    final subjects = all is Map ? all.cast<String, dynamic>() : const <String, dynamic>{};
    return [
      for (final m in planner.dayModules(subjects, s, stored))
        if (stored.contains(m.module)) (module: m.module, coef: m.coef),
    ];
  }

  Future<Map<String, Object?>> _misconceptionOptions(int moduleId) async {
    final subject = brainSubjectOf(moduleId);
    if (subject == null) return const {};
    return (await cdn.ladder(subject)).options;
  }

  Future<BrainModuleData> moduleData(int moduleId) async => loadBrainModule(
    db,
    moduleId,
    misconceptionMap: await _misconceptionOptions(moduleId),
    perSkillCap: lite() ? liteQuestionsPerSkill : null,
  );

  /// The live context of [moduleId] for a session (or a skill map / placement).
  /// [state]: the plan state to share (a day plan runs several modules on one state).
  Future<BrainRun?> run(int moduleId, {BrainPlanState? state}) async {
    final data = await moduleData(moduleId);
    if (!data.usable) return null;
    final subject = brainSubjectOf(moduleId)!;
    final ladder = await cdn.ladder(subject);
    final st = state ?? await readPlanState(db);
    final states = await brain.skillStates(moduleId);
    final cards = planCards(await brain.moduleCards(moduleId));
    final bac = bacDay();
    // no hint texts published: never "hint first" (the student would not see one).
    // Again cards: the picker itself never shows an item twice in a session
    // (spec 9.10, advisor 17 Dec), so no extra rule here.
    final params = ladder.isEmpty ? planParams.copyWith(hintBelowP: 0.0, hintB: 0.0) : planParams;
    final ctx = PlanCtx(
      skills: [for (final s in data.skills) s.skill],
      items: data.items,
      states: Map.of(states),
      cards: cards,
      today: today,
      bacPoints: await cdn.bacPoints(subject),
      bacDay: bac.day,
      itemLastSeen: await readSeen(db, moduleId),
      speed: st.speed(moduleId),
      params: params,
      priorFallback: await streamPriorNow(),
      // the bac cap hashes the card id like Brain.reviewCard does ('c:12' -> '12')
      cardKey: (item) => '${itemNumber(item) ?? item}',
    );
    return BrainRun(
      data: data,
      ctx: ctx,
      ladder: ladder,
      misconceptions: await cdn.misconceptions(subject),
      state: st,
      levelsBefore: {for (final s in ctx.skillIds) s: ctx.levelOfSkill(s).key},
    );
  }

  /// Spec 10.7: the mean rating over the day's modules (a module without 3
  /// rated skills starts there).
  Future<double> streamPriorNow() async =>
      streamPrior([for (final m in await dayModules()) await brain.skillStates(m.module)]);

  /// Today's plan; a plan cached by an older build (one module) is rebuilt.
  Future<TodayPlan?> cachedPlan() async {
    final p = TodayPlan.fromJson(await getJson(db, brainPlanKey));
    return p != null && p.day == today && p.dayPlan != null ? p : null;
  }

  /// Builds today's plan across the stream's subjects (spec 10.7) in the
  /// background and keeps it for the day.
  Future<TodayPlan?> computePlan() async {
    final st = await readPlanState(db);
    final bac = bacDay();
    final mods = <Map<String, Object?>>[];
    final datas = <int, BrainModuleData>{};
    for (final m in await dayModules()) {
      final data = await moduleData(m.module);
      if (!data.usable) continue;
      final subject = brainSubjectOf(m.module)!;
      datas[m.module] = data;
      mods.add({
        'module': m.module,
        'coef': m.coef,
        'ctx': planInputJson(
          data: data,
          states: await brain.skillStates(m.module),
          cards: planCards(await brain.moduleCards(m.module)),
          today: today,
          bacPoints: await cdn.bacPoints(subject),
          bacDay: bac.day,
          seen: await readSeen(db, m.module),
          speed: st.speed(m.module),
        ),
      });
    }
    if (mods.isEmpty) return null;
    final promise = st.promise;
    final out = await compute(dayPlanInIsolate, <String, Object?>{
      'mods': mods,
      'minutes': st.minutes,
      'history': [for (final h in st.history) h.toJson()],
      // "make it longer" today: the chosen minutes, no short plan (10.3)
      'longer': st.longerOn(today),
      'focus_s': st.focusCredit(today),
      // buildDayPlan keeps it only when it is a skill of the focus module
      'promise': promise != null && promise.day == today ? promise.skill : null,
    });
    final day = DayPlan.fromJson((out['day'] as Map).cast<String, dynamic>());
    final focus = int.tryParse(day.focus ?? '') ??
        (day.segments.isEmpty ? null : int.tryParse(day.segments.first.module)) ??
        (mods.first['module'] as int);
    final learn = out['learn'] as String?;
    Object? title;
    for (final s in datas[focus]?.skills ?? const <BrainSkillInfo>[]) {
      if (s.skill.id == learn) title = s.title;
    }
    if (title == null && learn != null && brainSubjectOf(focus) != null) {
      title = (await cdn.ladder(brainSubjectOf(focus)!)).skills[learn]?['short_title'];
    }
    final plan = TodayPlan(
      day: today,
      moduleId: focus,
      plan: dayPlanSummary(day, bacLine(today, bac.day, isEstimate: bac.estimate, hide: st.hideBac)),
      dayPlan: day,
      extras: [for (final e in out['extras'] as List) ?int.tryParse('$e')],
      learnSkill: learn,
      learnTitle: title,
      computedAtMs: now().millisecondsSinceEpoch,
      weak: {
        for (final e in ((out['weak'] as Map?) ?? const {}).entries)
          if (int.tryParse('${e.key}') case final int m) m: (e.value as num).toDouble(),
      },
    );
    await putJson(db, brainPlanKey, plan.toJson());
    return plan;
  }

  /// The last session's picks with their reasons (founder inspector).
  Future<void> savePicks(List<Pick> picks) =>
      putJson(db, brainPicksKey, [for (final p in picks.skip(picks.length > 60 ? picks.length - 60 : 0)) p.toJson()]);

  Future<List<Object?>> lastPicks() async {
    final v = await getJson(db, brainPicksKey);
    return v is List ? v : const [];
  }

  /// Stores what a session changed (seen days, speed) and its result.
  Future<void> saveRun(BrainRun run) async {
    run.state.setSpeed(run.moduleId, run.ctx.speed);
    await writeSeen(db, run.moduleId, run.ctx.itemLastSeen, today);
    await writePlanState(db, run.state);
  }

  /// Founder inspector text: today's plan.
  Future<String> describe() async {
    final p = await cachedPlan();
    if (p == null) return 'no plan for today yet';
    return 'focus ${p.moduleId}, ${p.plan.minutes} min${p.plan.short ? ' (short plan)' : ''}, '
        'learn ${p.learnSkill ?? '-'}, a bit more: ${p.extras.join(', ')}\n'
        '${const JsonEncoder.withIndent('  ').convert(p.dayPlan?.toJson() ?? p.plan.toJson())}';
  }
}

final brainCdnProvider = Provider<BrainCdn>((ref) {
  final now = ref.watch(brainClockProvider);
  return BrainCdn(
    ref.watch(appDatabaseProvider),
    today: () => brainDayOf(now()),
    weekly: () => SavingData.now(ref.read(dataSaverProvider)),
  );
});

final brainPlanServiceProvider = Provider<BrainPlanService>((ref) {
  return BrainPlanService(
    db: ref.watch(appDatabaseProvider),
    brain: ref.watch(brainProvider),
    cdn: ref.watch(brainCdnProvider),
    now: ref.watch(brainClockProvider),
    lite: () => ref.read(deviceLowEndProvider),
    config: () {
      final c = ref.read(catalogValueProvider);
      // the brain's own bac settings (SQL 164) win over app_config's
      return (
        config: brainBacConfig(c?.config ?? const <String, dynamic>{}, ref.read(brainSwitchProvider)),
        me: c?.me ?? const <String, dynamic>{},
      );
    },
  );
});

/// Today's plan card. null = brain off, nothing stored yet, or no V2 module.
class BrainPlanController extends AsyncNotifier<PlanCardState?> {
  bool _busy = false;

  @override
  Future<PlanCardState?> build() async {
    if (!ref.watch(brainEnabledProvider)) return null;
    final svc = ref.read(brainPlanServiceProvider);
    final p = await svc.cachedPlan();
    return p == null ? null : _view(p);
  }

  Future<PlanCardState> _view(TodayPlan p) async {
    final svc = ref.read(brainPlanServiceProvider);
    final st = await readPlanState(svc.db);
    final bac = svc.bacDay();
    return PlanCardState(
      plan: p,
      chosenMinutes: st.minutes,
      doneToday: st.doneOn(svc.today),
      extrasToday: st.extrasOn(svc.today),
      placementOffer: !st.placementOffered,
      bacEstimate: bac.estimate,
      longerOffer: longerOffer(svc.today, p.plan.short, st.lastLongerOffer),
    );
  }

  /// Home / Study opened (or 3 s after the first frame): build today's plan
  /// in the background when there is none; full phones may refresh it after
  /// [stale]. Never throws, never blocks a screen.
  Future<void> ensure({bool force = false, Duration stale = const Duration(minutes: 30)}) async {
    if (_busy || !ref.read(brainEnabledProvider)) return;
    _busy = true;
    try {
      final svc = ref.read(brainPlanServiceProvider);
      final cached = await svc.cachedPlan();
      final age = cached == null ? null : svc.now().millisecondsSinceEpoch - cached.computedAtMs;
      final lite = svc.lite();
      final need = cached == null || force || (!lite && age != null && age > stale.inMilliseconds);
      if (!need) {
        if (state.value == null) state = AsyncData(await _view(cached));
        return;
      }
      final p = await svc.computePlan();
      state = AsyncData(p == null ? null : await _view(p));
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain plan');
    } finally {
      _busy = false;
    }
  }

  /// The student chose 10 / 15 / 20 / 30 minutes (the small sheet).
  Future<void> setMinutes(int m) async {
    final svc = ref.read(brainPlanServiceProvider);
    final st = await readPlanState(svc.db);
    st.minutes = m;
    await writePlanState(svc.db, st);
    await ensure(force: true);
  }

  Future<void> hideBac() async {
    final svc = ref.read(brainPlanServiceProvider);
    final st = await readPlanState(svc.db);
    st.hideBac = true;
    await writePlanState(svc.db, st);
    await ensure(force: true);
  }

  /// The weekly "make it longer" tap: [longer] = the full plan today.
  Future<void> answerLonger({required bool longer}) async {
    final svc = ref.read(brainPlanServiceProvider);
    final st = await readPlanState(svc.db);
    st.longerAnswered(svc.today, longer: longer);
    await writePlanState(svc.db, st);
    if (longer) {
      await ensure(force: true);
    } else {
      await refresh();
    }
  }

  Future<void> dismissPlacement() async {
    final svc = ref.read(brainPlanServiceProvider);
    final st = await readPlanState(svc.db);
    st.placementDismissed();
    await writePlanState(svc.db, st);
    await refresh();
  }

  /// Re-reads the settings (after a session, a placement ...).
  Future<void> refresh() async {
    final svc = ref.read(brainPlanServiceProvider);
    final p = await svc.cachedPlan();
    state = AsyncData(p == null ? null : await _view(p));
  }
}

final brainPlanProvider = AsyncNotifierProvider<BrainPlanController, PlanCardState?>(BrainPlanController.new);

/// The skill ratings + skills of one module, for the skill map (brain on only).
final brainSkillMapProvider = FutureProvider.autoDispose.family<BrainRun?, int>((ref, moduleId) async {
  if (!ref.watch(brainEnabledProvider)) return null;
  // read again when the subject's chapters have arrived (the subject page
  // downloads them; the map itself never adds a download)
  ref.watch(contentV2StudyModuleProvider(moduleId).select((v) => v.value));
  return ref.read(brainPlanServiceProvider).run(moduleId);
});

/// Solo game levels (spec 13): the module's question -> (skill, difficulty) and ratings, preloaded
/// so a level can order its pool at once. null = brain off / not loaded yet.
class BrainGameOrder {
  const BrainGameOrder(this.skillOf, this.states, this.prior);
  final Map<int, String> skillOf;
  final Map<String, SkillRating> states;
  final double prior;

  /// The pool ids ordered by closeness to 85 % (spec 13). [level] = 1..3 difficulty of each id.
  List<String> order(List<(String id, int level)> pool) {
    final items = [
      for (final p in pool)
        PlanItem(
          id: p.$1,
          kind: 'q',
          skill: skillOf[int.tryParse(p.$1.startsWith('q:') ? p.$1.substring(2) : '')],
          difficulty: p.$2,
        ),
    ];
    return orderGamePool(items, states, prior: prior);
  }
}

final brainGameOrderProvider = FutureProvider.family<BrainGameOrder?, int>((ref, moduleId) async {
  if (!ref.watch(brainEnabledProvider)) return null;
  final svc = ref.read(brainPlanServiceProvider);
  final data = await loadBrainModule(svc.db, moduleId);
  final states = await svc.brain.skillStates(moduleId);
  final skillOf = <int, String>{
    for (final i in data.items)
      if (!i.isCard && i.skill != null && itemNumber(i.id) != null) itemNumber(i.id)!: i.skill!,
  };
  // V1 ids of the same questions (game pools use the lesson question id)
  return BrainGameOrder(skillOf, states, studentPrior(states, [for (final s in data.skills) s.skill.id]));
});
