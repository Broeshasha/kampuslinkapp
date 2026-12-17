import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/box_migration.dart' show brainDayOf;
import '../../brain/elo.dart';
import '../../brain/plan_core.dart';
import '../../brain/planner.dart';
import '../../core/device/device_class.dart' show deviceLowEndProvider;
import '../../core/logging/logger.dart';
import '../catalog/catalog.dart' show catalogValueProvider;
import '../db/app_database.dart';
import '../providers.dart' show appDatabaseProvider;
import '../../brain/skill_levels.dart' show SkillLevelName;
import 'brain_config.dart' show brainClockProvider, brainEnabledProvider;
import 'brain_plan_data.dart';
import 'brain_providers.dart' show brainProvider;
import 'brain_service.dart';

/// Brain V1 stage 2 (BRAIN_V1_SPEC.md 8-15): today's plan, built in the
/// background (compute) and kept for the day; a session's live context.
/// Everything is behind brainEnabledProvider: while it is off nothing here
/// runs and no screen changes.

/// Lite phones (<= ~3 GB RAM, core/device/device_class.dart): fewer
/// candidates per skill, and the plan is computed once a day only.
const liteQuestionsPerSkill = 8;

/// The plan the Home card shows (cached for the day in key_values).
class TodayPlan {
  const TodayPlan({
    required this.day,
    required this.moduleId,
    required this.plan,
    this.learnSkill,
    this.learnTitle,
    required this.computedAtMs,
  });

  final int day;
  final int moduleId;
  final DailyPlan plan;
  final String? learnSkill;

  /// {ar, fr, en} short title of the learn block's skill (null = unknown).
  final Object? learnTitle;
  final int computedAtMs;

  Map<String, Object?> toJson() => {
    'day': day,
    'module': moduleId,
    'plan': plan.toJson(),
    'learn_skill': learnSkill,
    'learn_title': learnTitle,
    'at': computedAtMs,
  };

  static TodayPlan? fromJson(Object? v) {
    if (v is! Map) return null;
    try {
      return TodayPlan(
        day: (v['day'] as num).toInt(),
        moduleId: (v['module'] as num).toInt(),
        plan: DailyPlan.fromJson((v['plan'] as Map).cast<String, dynamic>()),
        learnSkill: v['learn_skill'] as String?,
        learnTitle: v['learn_title'],
        computedAtMs: (v['at'] as num?)?.toInt() ?? 0,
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

/// Input of the background plan (plain JSON: works on the web too).
Map<String, Object?> _planInIsolate(Map<String, Object?> input) {
  final ctx = planCtxFromJson((input['ctx'] as Map).cast<String, Object?>());
  final plan = buildPlan(
    ctx,
    chosenMinutes: (input['minutes'] as num).toInt(),
    history: [for (final h in input['history'] as List) PlanHistory.fromJson((h as Map).cast<String, dynamic>())],
    bacIsEstimate: input['bac_estimate'] == true,
    hideBac: input['hide_bac'] == true,
    promise: input['promise'] as String?,
  );
  String? learn;
  for (final b in plan.blocks) {
    if (b.kind == 'learn') learn = b.skill;
  }
  return {'plan': plan.toJson(), 'learn': learn};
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

  /// app_config (bac_date, bac_date_confirmed) and me (bac_stream).
  final ({Map<String, dynamic> config, Map<String, dynamic> me}) Function() config;

  int get today => brainDayOf(now());

  /// The bac day from app_config (an estimate until confirmed), or null.
  ({int? day, bool estimate}) bacDay() {
    final c = config().config;
    final at = DateTime.tryParse('${c['bac_date'] ?? ''}');
    return (day: at == null ? null : brainDayOf(at), estimate: c['bac_date_confirmed'] != true);
  }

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

  /// Today's module: the recap promise's, else the one studied most recently, else the first.
  Future<int?> todayModule(BrainPlanState st) async {
    final mods = await storedModules();
    if (mods.isEmpty) return null;
    final p = st.promise;
    if (p != null && p.day == today && mods.contains(p.module)) return p.module;
    int? best;
    var bestDay = -1;
    for (final m in mods) {
      final states = await brain.skillStates(m);
      var last = -1;
      for (final r in states.values) {
        if (r.lastDay > last) last = r.lastDay;
      }
      if (last > bestDay) {
        best = m;
        bestDay = last;
      }
    }
    return best ?? mods.first;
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
  Future<BrainRun?> run(int moduleId) async {
    final data = await moduleData(moduleId);
    if (!data.usable) return null;
    final subject = brainSubjectOf(moduleId)!;
    final ladder = await cdn.ladder(subject);
    final st = await readPlanState(db);
    final states = await brain.skillStates(moduleId);
    final cards = planCards(await brain.moduleCards(moduleId));
    final bac = bacDay();
    // no hint texts published: never "hint first" (the student would not see one)
    // advisor 17 Dec: an Again card comes back in the NEXT session, never
    // in the same one (againGap 0; the card is due again from today)
    final base = planParams.copyWith(againGap: 0);
    final params = ladder.isEmpty ? base.copyWith(hintBelowP: 0.0, hintB: 0.0) : base;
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

  Future<TodayPlan?> cachedPlan() async {
    final p = TodayPlan.fromJson(await getJson(db, brainPlanKey));
    return p != null && p.day == today ? p : null;
  }

  /// Builds today's plan in the background and keeps it for the day.
  Future<TodayPlan?> computePlan() async {
    final st = await readPlanState(db);
    final module = await todayModule(st);
    if (module == null) return null;
    final data = await moduleData(module);
    if (!data.usable) return null;
    final subject = brainSubjectOf(module)!;
    final ladder = await cdn.ladder(subject);
    final bac = bacDay();
    final promise = st.promise;
    final input = <String, Object?>{
      'ctx': planInputJson(
        data: data,
        states: await brain.skillStates(module),
        cards: planCards(await brain.moduleCards(module)),
        today: today,
        bacPoints: await cdn.bacPoints(subject),
        bacDay: bac.day,
        seen: await readSeen(db, module),
        speed: st.speed(module),
      ),
      'minutes': st.minutes,
      // "make it longer" today: the chosen minutes, no short plan
      'history': st.longerOn(today) ? const <Object?>[] : [for (final h in st.history) h.toJson()],
      'bac_estimate': bac.estimate,
      'hide_bac': st.hideBac,
      'promise': promise != null && promise.day == today && promise.module == module ? promise.skill : null,
    };
    final out = await compute(_planInIsolate, input);
    final learn = out['learn'] as String?;
    Object? title;
    for (final s in data.skills) {
      if (s.skill.id == learn) title = s.title;
    }
    title ??= learn == null ? null : ladder.skills[learn]?['short_title'];
    final plan = TodayPlan(
      day: today,
      moduleId: module,
      plan: DailyPlan.fromJson((out['plan'] as Map).cast<String, dynamic>()),
      learnSkill: learn,
      learnTitle: title,
      computedAtMs: now().millisecondsSinceEpoch,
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
    return 'module ${p.moduleId}, ${p.plan.minutes} min${p.plan.short ? ' (short plan)' : ''}, '
        'learn ${p.learnSkill ?? '-'}\n${const JsonEncoder.withIndent('  ').convert(p.plan.toJson())}';
  }
}

final brainCdnProvider = Provider<BrainCdn>((ref) {
  final now = ref.watch(brainClockProvider);
  return BrainCdn(ref.watch(appDatabaseProvider), today: () => brainDayOf(now()));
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
      return (config: c?.config ?? const <String, dynamic>{}, me: c?.me ?? const <String, dynamic>{});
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
      longerOffer: p.plan.short && st.longerOffer(svc.today),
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
