// Brain V1 stage 2: a day across subjects (spec BRAIN_V1_SPEC.md 10.7, advisor 17 Dec). The Dart port must replay
// tools/brain/vectors/day.json (written by tools/brain/make_plan_vectors.py) exactly (tolerance 1e-6).
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/bac_cap.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/brain/placement.dart';
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/brain/planner.dart';

import 'plan_fixture.dart';
import 'vectors.dart';

void main() {
  final v = loadVector('day.json');
  final fxs = v['fixtures'] as Map<String, dynamic>;
  final coefs = [for (final c in v['coefs'] as List) (c[0] as String, dbl(c[1]))];
  final bacSubjects = v['bac_subjects'] as Map<String, dynamic>;

  /// make_plan_vectors.py extra_due: 8 more cards due yesterday (11 due with the fixture's 3).
  Map<String, dynamic> extraDue(String prefix, int today) => {
        for (final i in ['D/c0', 'D/c1', 'D/c2', 'E/c0', 'E/c1', 'E/c2', 'F/c0', 'F/c1'])
          '$prefix$i': {
            'id': '$prefix$i', 's': 4.0, 'd': 5.0, 'due': today - 1, 'last': today - 5, 'reps': 2, 'lapses': 0,
          },
      };

  List<DayModule> mods([double speed = 1.0, int? today, bool extra = false]) {
    const pre = {'m1': '', 'm2': 'Y'};
    return [
      for (final (m, c) in coefs)
        (
          module: m,
          ctx: ctxOf(fxs[m] as Map<String, dynamic>,
              speed: speed,
              today: today,
              extraCards: extra && pre.containsKey(m)
                  ? extraDue(pre[m]!, ((fxs[m] as Map<String, dynamic>)['today'] as num).toInt())
                  : null),
          coef: c
        ),
    ];
  }

  Map<String, double> credit(Object? j) =>
      {for (final e in ((j as Map?) ?? const {}).entries) e.key as String: dbl(e.value)};

  test('stream modules, subject coefs, official placement', () {
    (v['stream_modules'] as Map).forEach((stream, want) {
      final got = streamModules(bacSubjects, stream as String);
      expect([for (final m in got) [m.module, m.subject, m.coef]], want, reason: stream);
    });
    (v['subject_coefs'] as Map).forEach((stream, want) {
      final got = subjectCoefs(bacSubjects, stream as String);
      expect([for (final c in got) [c.$1, c.$2]], want, reason: stream);
    });
    (v['placement_official'] as Map).forEach((stream, want) {
      expect(placementAllocate(subjectCoefs(bacSubjects, stream as String)), want, reason: stream);
    });
  });

  test('day modules: official first, every other stream module with weight 1', () {
    for (final c in v['day_modules'] as List) {
      final got = dayModules(bacSubjects, c['stream'] as String, [for (final i in c['ids'] as List) (i as num).toInt()]);
      expect([for (final m in got) [m.module, m.subject, m.coef]], c['out'], reason: '$c');
    }
  });

  test('module needs', () {
    for (final m in mods()) {
      near(moduleNeed(m.ctx, m.coef), (v['needs'] as Map)[m.module], 'need ${m.module}');
    }
  });

  test('focus choice', () {
    for (final f in v['focus'] as List) {
      final ex = {for (final e in (f['exclude'] as List? ?? const [])) e as String};
      expect(chooseFocus(mods(), credit(f['focus_s']), dbl(f['finish_s']), exclude: ex), f['out'], reason: '$f');
    }
  });

  for (final d in v['days'] as List) {
    test('day ${d['name']}', () {
      final inp = d['in'] as Map<String, dynamic>;
      final plan = buildDayPlan(
        mods(inp['speed'] == null ? 1.0 : dbl(inp['speed']), (inp['today'] as num?)?.toInt(),
            inp['extra_cards'] as bool? ?? false),
        chosenMinutes: (inp['chosen_minutes'] as num).toInt(),
        history: [for (final h in (inp['history'] as List? ?? const [])) PlanHistory.fromJson(h as Map<String, dynamic>)],
        daily5: inp['daily5'] == null ? null : [for (final x in inp['daily5'] as List) (x[0] as String, x[1] as String)],
        focusS: credit(inp['focus_s']),
      );
      final want = d['out'] as Map<String, dynamic>;
      final got = plan.toJson();
      expect(got['minutes'], want['minutes']);
      expect(got['short'], want['short']);
      expect(got['focus'], want['focus']);
      expect(got['focus2'], want['focus2']);
      expect(got['bac_mode'], want['bac_mode']);
      expect(got.keys.toSet(), want.keys.toSet());
      final fc = focusCredit(plan);
      expect(fc.keys.toSet(), (d['focus_credit'] as Map).keys.toSet());
      fc.forEach((k, s) => near(s, (d['focus_credit'] as Map)[k], 'focus credit $k'));
      near(got['finish_s'], want['finish_s'], 'finish');
      final ws = want['segments'] as List;
      final gs = got['segments'] as List;
      expect(gs.length, ws.length);
      for (var i = 0; i < ws.length; i++) {
        final w = ws[i] as Map<String, dynamic>, g = gs[i] as Map<String, Object?>;
        expect(g['module'], w['module'], reason: 'segment $i');
        expect(g['focus'], w['focus'], reason: 'segment $i focus');
        final wb = w['blocks'] as List, gb = g['blocks'] as List;
        expect(gb.length, wb.length, reason: 'segment $i blocks');
        for (var j = 0; j < wb.length; j++) {
          final wj = wb[j] as Map<String, dynamic>, gj = gb[j] as Map<String, Object?>;
          expect(gj.keys.toSet(), wj.keys.toSet(), reason: 'segment $i block $j keys');
          for (final k in wj.keys) {
            near(gj[k], wj[k], 'segment $i block $j $k');
          }
        }
      }
      // round trip (the plan is cached on the phone)
      expect(DayPlan.fromJson(plan.toJson()).toJson(), got);
    });
  }

  test('stream prior: mean of rated skills over all modules (>= 3), else 0', () {
    final all = [for (final m in mods()) m.ctx.states];
    final th = [for (final st in all) for (final r in st.values) if (r.n >= 2) r.theta];
    near(streamPrior(all), th.reduce((a, b) => a + b) / th.length, 'stream prior');
    expect(streamPrior([all.last]), 0.0);
    // a never-started module uses the stream prior as its fallback
    final m3 = ctxOf(fxs['m3'] as Map<String, dynamic>, priorFallback: streamPrior(all));
    near(m3.prior, streamPrior(all), 'm3 prior');
  });

  test('daySession: last segment gets the time left, carry gives a safe item first', () {
    final m = mods().first;
    final plan = buildDayPlan(mods(), chosenMinutes: 15);
    final seg = plan.segments.last;
    // the earlier segments ended early (only 20 s used): the last block gets all the time left
    final ses = daySession(m.ctx, seg, 20, plan.finishS, last: true, carry: const [true, false, false]);
    expect(ses.finishS, plan.finishS - 20);
    expect(ses.carry, [false, false]);
    final other = seg.blocks.take(seg.blocks.length - 1).fold<double>(0, (a, b) => a + b.budgetS);
    expect(plan.finishS - 20 - other, greaterThan(seg.blocks.last.budgetS));
    near(ses.blocks.last.budgetS, plan.finishS - 20 - other, 'last block budget');
    // used more than planned: the last block keeps its own budget
    near(daySession(m.ctx, seg, 200, plan.finishS, last: true).blocks.last.budgetS, seg.blocks.last.budgetS, 'kept');
    final pk = ses.next()!;
    expect(pk.group, 'safe');
    expect(pk.reason, 'safe item after 2 misses');
  });

  test('a card review in a plan session goes through the bac cap (3.2)', () {
    final fx = Map<String, dynamic>.of(fxs['m1'] as Map<String, dynamic>);
    final today = (fx['today'] as num).toInt();
    // bac 60 days away: cap = today + 46, outside the spread window; a long Good interval must be capped
    fx['bac_day'] = today + 60;
    fx['cards'] = {
      'A/c2': {'id': 'A/c2', 's': 200.0, 'd': 4.0, 'due': today, 'last': today - 200, 'reps': 6, 'lapses': 0},
    };
    final ctx = ctxOf(fx);
    final ses = PlanSession(ctx, [PlanBlock(kind: 'review', budgetS: 120)], 120);
    final pk = ses.next()!;
    expect(pk.item, 'A/c2');
    ses.record(pk, correct: true, timeMs: 12000);
    final card = ctx.cards['A/c2']!;
    final raw = Fsrs()
        .review(FsrsCard(id: 0, s: 200.0, d: 4.0, due: today, last: today - 200, reps: 6, lapses: 0), Grade.good, today);
    expect(raw.card.due, greaterThan(today + 46));
    expect(card.due, bacCapDueKey('A/c2', raw.card.due, today, today + 60));
    expect(card.due, lessThanOrEqualTo(today + 46));
  });
}
