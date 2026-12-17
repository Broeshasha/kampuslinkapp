import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/elo.dart' show SkillRating;
import '../../brain/recap_notes.dart';
import '../../data/brain/brain_config.dart' show brainEnabledProvider;
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import 'brain_strings.dart';

/// Pure (tested): the recap's one kind line.
String recapText(BrainStrings b, Recap r, String? skillTitle) {
  final first = b.recapRight(r.right);
  return r.skill == null ? first : '$first ${b.recapPromise(skillTitle ?? r.skill!)}';
}

/// Brain V1 stage 2 (spec 14): ONE kind line right after a Night Battle or a
/// challenge ("You got x right." + maybe "Tomorrow's plan includes `<skill>`
/// again."). Scoring is unchanged; no other student is named. Brain off =
/// nothing at all. [answers]: (question id or null, right) in game order.
Future<void> showBrainRecap(
  BuildContext context,
  WidgetRef ref,
  List<(int?, bool)> answers,
) async {
  if (!ref.read(brainEnabledProvider) || answers.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final b = BrainStrings.of(context);
  final svc = ref.read(brainPlanServiceProvider);
  try {
    // the game's answers are stored first (half weight): wait for them
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final list = <RecapAnswer>[];
    final moduleOf = <String, int>{};
    for (final (qid, ok) in answers) {
      final info = qid == null ? null : await svc.brain.questionInfo(qid);
      final skill = info?.skillId;
      if (skill != null && info?.moduleId != null) moduleOf[skill] = info!.moduleId!;
      list.add(RecapAnswer(skill: skill, correct: ok));
    }
    final states = <String, SkillRating>{};
    for (final m in moduleOf.values.toSet()) {
      states.addAll(await svc.brain.skillStates(m));
    }
    final r = recapLine(list, states);
    String? title;
    if (r.skill != null) {
      final m = moduleOf[r.skill]!;
      final data = await loadBrainModule(svc.db, m);
      title = data.skillTitle(r.skill, b.lang, await svc.cdn.ladder(brainSubjectOf(m) ?? ''));
      // the promise is kept: tomorrow's practice block starts with it
      final st = await readPlanState(svc.db);
      st.promise = (day: svc.today + 1, module: m, skill: r.skill!);
      await writePlanState(svc.db, st);
    }
    messenger?.showSnackBar(
      SnackBar(
        key: const ValueKey('brain-recap'),
        content: Text(recapText(b, r, title)),
        duration: const Duration(seconds: 6),
      ),
    );
  } catch (_) {
    // never in the way of the game's own result
  }
}
