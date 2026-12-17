// Shared helpers for the stage 2 vector tests (picker / planner / daily5 / day). Builds PlanCtx from a vector fixture.
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/elo.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/brain/plan_core.dart';

import 'vectors.dart';

PlanItem itemOf(Map<String, dynamic> j) => PlanItem(
      id: j['id'] as String,
      kind: (j['kind'] as String?) ?? 'q',
      skill: j['skill'] as String?,
      difficulty: (j['difficulty'] as num?)?.toInt(),
      expectedTimeS: j['expected_time_s'] as num?,
      mc: {for (final e in ((j['mc'] as Map?) ?? const {}).entries) e.key as String: e.value as String},
      b: (j['b'] as num?)?.toDouble(),
    );

Map<String, SkillRating> statesOf(Map<String, dynamic> j) => {
      for (final e in j.entries)
        e.key: SkillRating(
          theta: dbl((e.value as List)[0]),
          n: dbl((e.value as List)[1]),
          lastDay: ((e.value as List)[2] as num).toInt(),
        ),
    };

/// [today]: another day than the fixture's (bac mode cases); [extraCards]: more reviewed cards {id: card}
/// (make_plan_vectors.py make_ctx).
PlanCtx ctxOf(Map<String, dynamic> fx,
    {double speed = 1.0,
    PlanParams params = planParams,
    double priorFallback = 0.0,
    int? today,
    Map<String, dynamic>? extraCards}) {
  final skills = [
    for (final s in fx['skills'] as List)
      PlanSkill(
        id: s['id'] as String,
        chapter: s['chapter'] as String?,
        order: (s['order'] as num).toInt(),
        prereqs: [for (final p in s['prereqs'] as List) p as String],
        bacPriority: s['bac_priority'] as String?,
      ),
  ];
  final cards = <String, FsrsCard>{
    for (final e in {...(fx['cards'] as Map<String, dynamic>), ...?extraCards}.entries)
      e.key: FsrsCard(
        id: 0,
        s: dbl(e.value['s']),
        d: dbl(e.value['d']),
        due: (e.value['due'] as num).toInt(),
        last: (e.value['last'] as num).toInt(),
        reps: (e.value['reps'] as num).toInt(),
        lapses: (e.value['lapses'] as num).toInt(),
      ),
  };
  return PlanCtx(
    skills: skills,
    items: [for (final i in fx['items'] as List) itemOf(i as Map<String, dynamic>)],
    states: statesOf(fx['states'] as Map<String, dynamic>),
    cards: cards,
    today: today ?? (fx['today'] as num).toInt(),
    bacPoints: {
      for (final e in (fx['bac_frequency'] as Map<String, dynamic>).entries) e.key: dbl(e.value['points']),
    },
    bacDay: (fx['bac_day'] as num?)?.toInt(),
    speed: speed,
    params: params,
    priorFallback: priorFallback,
  );
}

void near(Object? actual, Object? expected, String what) {
  if (expected == null) {
    expect(actual, isNull, reason: what);
  } else if (expected is num) {
    expect(actual, isA<num>(), reason: what);
    expect((actual as num).toDouble(), closeTo(expected.toDouble(), tol), reason: what);
  } else {
    expect(actual, expected, reason: what);
  }
}
