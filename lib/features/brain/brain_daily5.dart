import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/elo.dart' show SkillRating;
import '../../brain/plan_core.dart';
import '../../brain/planner.dart';
import '../../brain/skill_levels.dart';
import '../../data/brain/brain_config.dart' show brainEnabledProvider;
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import '../../ui/fhemt/core/core_loop.dart' show GameQuestion;

/// Brain V1 stage 2, personal Daily 5 (spec 12). The day's file: 5 questions
/// = today's 5 as they are; 15 candidates = the phone picks 5 for this
/// student (kept for the day, so a closed app resumes the same 5). Brain off
/// (or any problem) = the file's first 5, the shared Daily 5.
Future<List<GameQuestion>> personalDaily5(Ref ref, List<GameQuestion> qs) async {
  final shared = qs.take(5).toList();
  if (qs.length <= 5 || !ref.read(brainEnabledProvider)) return shared;
  try {
    final svc = ref.read(brainPlanServiceProvider);
    final today = svc.today;
    final st = await readPlanState(svc.db);
    final kept = st.daily5On(today);
    if (kept != null && kept.length == 5 && kept.every((i) => i >= 0 && i < qs.length)) {
      return [for (final i in kept) qs[i]];
    }
    final cands = <PlanItem>[];
    final modules = <int>{};
    for (var i = 0; i < qs.length; i++) {
      final id = qs[i].questionId;
      final info = id == null ? null : await svc.brain.questionInfo(id);
      if (info?.moduleId != null && info?.skillId != null) modules.add(info!.moduleId!);
      cands.add(PlanItem(id: '$i', kind: 'q', skill: info?.skillId, difficulty: info?.difficulty));
    }
    final states = <String, SkillRating>{};
    for (final m in modules) {
      states.addAll(await svc.brain.skillStates(m));
    }
    final weak = [
      for (final e in states.entries)
        if (levelOf(e.value) == SkillLevel.learning || levelOf(e.value) == SkillLevel.gettingThere) e.key,
    ];
    final ids = daily5Select(cands, states, today, weak: weak, prior: studentPrior(states, states.keys.toList()));
    final idx = [for (final s in ids) int.parse(s)];
    if (idx.length != 5) return shared;
    st.setDaily5(today, idx);
    await writePlanState(svc.db, st);
    return [for (final i in idx) qs[i]];
  } catch (_) {
    return shared;
  }
}
