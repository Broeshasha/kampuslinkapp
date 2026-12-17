// Brain V1 stage 2: the Dart port must replay the 4 shared vector files written by tools/brain/make_plan_vectors.py
// exactly (tolerance 1e-6). Spec: docs/claude/BRAIN_V1_SPEC.md sections 8-15.
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/elo.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/brain/placement.dart';
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/brain/planner.dart';
import 'package:kampuslink/brain/recap_notes.dart';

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

PlanCtx ctxOf(Map<String, dynamic> fx, {double speed = 1.0, PlanParams params = planParams}) {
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
    for (final e in (fx['cards'] as Map<String, dynamic>).entries)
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
    today: (fx['today'] as num).toInt(),
    bacPoints: {
      for (final e in (fx['bac_frequency'] as Map<String, dynamic>).entries) e.key: dbl(e.value['points']),
    },
    bacDay: (fx['bac_day'] as num?)?.toInt(),
    speed: speed,
    params: params,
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

void main() {
  group('picker.json', () {
    final v = loadVector('picker.json');
    final fx = v['fixture'] as Map<String, dynamic>;
    final basics = v['basics'] as Map<String, dynamic>;

    test('hash31, rng, prior, bac weight, groups, P', () {
      for (final h in basics['hash31'] as List) {
        expect(hash31(h['in'] as String), h['out']);
      }
      for (final r in basics['rng'] as List) {
        final g = Rng((r['seed'] as num).toInt());
        expect([for (var i = 0; i < 5; i++) g.nextInt()], r['ints']);
      }
      final ctx = ctxOf(fx);
      near(ctx.prior, basics['prior'], 'prior');
      (basics['bac_weight'] as Map).forEach((s, w) => near(ctx.bacW(s as String), w, 'bac_w $s'));
      (basics['bac_weight_no_date'] as Map).forEach((s, w) {
        final pts = {for (final e in (fx['bac_frequency'] as Map).entries) e.key as String: dbl(e.value['points'])};
        near(bacWeight(s as String, pts, null, null, 40.0), w, 'bac_w no date $s');
      });
      expect(ctx.readySkills(), basics['ready']);
      expect(ctx.weakSkills(), basics['weak']);
      expect(ctx.dueCards(), basics['due']);
      expect(ctx.learnSkill(), basics['learn_skill']);
      (basics['question_p'] as Map).forEach((i, p) => near(ctx.qp(ctx.items[i]!), p, 'qp $i'));
      (basics['card_p'] as Map).forEach((c, p) => near(cardP(ctx.cards[c]!, ctx.today, ctx.fsrs), p, 'card_p $c'));
      for (final s in basics['speed_update'] as List) {
        near(speedUpdate(dbl(s['speed']), (s['time_ms'] as num).toInt(), s['expected'] as num?), s['out'], 'speed');
      }
      for (final e in basics['explanation_for'] as List) {
        final x = explanationFor(ctx.items[e['item']], e['chosen'] as String?);
        expect(x.kind, e['out']['kind']);
        expect(x.misconception, e['out']['misconception']);
      }
    });

    for (final s in v['sessions'] as List) {
      test('session ${s['name']}', () {
        final params = (s['params']?['again_gap'] != null)
            ? planParams.copyWith(againGap: (s['params']['again_gap'] as num).toInt())
            : planParams;
        final ctx = ctxOf(fx, params: params);
        final blocks = [for (final b in s['blocks'] as List) PlanBlock.fromJson(b as Map<String, dynamic>)];
        final ses = PlanSession(ctx, blocks, dbl(s['finish_s']));
        final answers = [for (final a in s['answers'] as List) a as bool];
        final out = s['out'] as Map<String, dynamic>;
        final steps = out['steps'] as List;
        var k = 0;
        for (var i = 0; i < steps.length; i++) {
          final want = steps[i] as Map<String, dynamic>;
          final pk = ses.next();
          expect(pk, isNotNull, reason: 'step $i');
          final wp = want['pick'] as Map<String, dynamic>;
          final got = pk!.toJson();
          for (final key in wp.keys) {
            near(got[key], wp[key], 'step $i $key');
          }
          Feedback fb;
          if (pk.isAnswerable) {
            final ok = k < answers.length ? answers[k] : true;
            k++;
            final it = ctx.items[pk.item]!;
            fb = ses.record(pk,
                correct: ok,
                timeMs: (it.expectedTimeS! * 1000).toInt(),
                hintUsed: pk.hint,
                chosen: ok ? null : '0');
          } else {
            fb = ses.record(pk, timeMs: 0);
          }
          final we = want['explain'] as Map?;
          if (we == null) {
            expect(fb.explain, isNull, reason: 'step $i explain');
          } else {
            expect(fb.explain!.kind, we['kind'], reason: 'step $i explain');
            expect(fb.explain!.misconception, we['misconception'], reason: 'step $i mc');
          }
          expect(fb.pulled, want['pulled'], reason: 'step $i pulled');
          near(ses.elapsed, want['elapsed'], 'step $i elapsed');
        }
        expect(ses.next(), isNull);
        expect(ses.ended, out['ended']);
        expect(ctx.resting.toList()..sort(), out['resting']);
        (out['states'] as Map).forEach((sk, st) {
          final r = ctx.states[sk]!;
          near(r.theta, st[0], 'theta $sk');
          near(r.n, st[1], 'n $sk');
          expect(r.lastDay, st[2]);
        });
        (out['cards'] as Map).forEach((c, w) {
          final card = ctx.cards[c]!;
          near(card.s, w['s'], 's $c');
          near(card.d, w['d'], 'd $c');
          expect([card.due, card.last, card.reps, card.lapses], [w['due'], w['last'], w['reps'], w['lapses']],
              reason: 'card $c');
        });
        expect(ctx.cards.length, (out['cards'] as Map).length);
        near(ctx.speed, out['speed'], 'speed');
      });
    }
  });

  group('planner.json', () {
    final v = loadVector('planner.json');
    final fx = v['fixture'] as Map<String, dynamic>;

    for (final c in v['plans'] as List) {
      test('plan ${c['name']}', () {
        final inp = c['in'] as Map<String, dynamic>;
        final ctx = ctxOf(fx, speed: dbl(inp['speed']));
        final plan = buildPlan(
          ctx,
          chosenMinutes: (inp['chosen_minutes'] as num).toInt(),
          history: [for (final h in (inp['history'] as List? ?? const [])) PlanHistory.fromJson(h as Map<String, dynamic>)],
          daily5: (inp['daily5'] as List?)?.cast<String>(),
          daily5Done: inp['daily5_done'] as bool? ?? false,
          hideBac: inp['hide_bac'] as bool? ?? false,
          promise: inp['promise'] as String?,
        );
        final want = c['out'] as Map<String, dynamic>;
        final got = plan.toJson();
        expect(got['minutes'], want['minutes']);
        expect(got['short'], want['short']);
        near(got['finish_s'], want['finish_s'], 'finish');
        expect(got['bac'], want['bac']);
        final wb = want['blocks'] as List;
        final gb = got['blocks'] as List;
        expect(gb.length, wb.length);
        for (var i = 0; i < wb.length; i++) {
          final w = wb[i] as Map<String, dynamic>;
          final g = gb[i] as Map<String, Object?>;
          expect(g.keys.toSet(), w.keys.toSet(), reason: 'block $i keys');
          for (final k in w.keys) {
            near(g[k], w[k], 'block $i $k');
          }
        }
      });
    }

    test('plan_minutes, bac_line, extra', () {
      for (final p in v['plan_minutes'] as List) {
        final r = planMinutes((p['chosen'] as num).toInt(),
            [for (final h in p['history'] as List) PlanHistory.fromJson(h as Map<String, dynamic>)]);
        expect([r.$1, r.$2], [p['minutes'], p['short']], reason: '$p');
      }
      for (final b in v['bac_line'] as List) {
        final r = bacLine((b['today'] as num).toInt(), (b['bac_day'] as num?)?.toInt(),
            isEstimate: b['estimate'] as bool, hide: b['hide'] as bool);
        expect(r?.toJson(), b['out']);
      }
      for (final e in v['extra_allowed'] as List) {
        expect(extraAllowed((e['extras_today'] as num).toInt()), e['allowed']);
      }
      final (blocks, s) = extraBlocks();
      expect(s, 300);
      expect(blocks.single.kind, (v['extra_blocks'] as List).single['kind']);
      near(blocks.single.budgetS, (v['extra_blocks'] as List).single['budget_s'], 'extra budget');
    });
  });

  group('placement.json', () {
    final v = loadVector('placement.json');
    List<(String, int)> coefsOf(List l) => [for (final c in l) (c[0] as String, (c[1] as num).toInt())];
    final bank = {
      for (final e in (v['bank'] as Map<String, dynamic>).entries)
        e.key: [
          for (final q in e.value as List)
            PlacementQuestion(
                id: q['id'] as String,
                cluster: q['cluster'] as String?,
                skill: q['skill'] as String?,
                difficulty: (q['difficulty'] as num?)?.toInt()),
        ],
    };

    test('allocate', () {
      for (final a in v['allocate'] as List) {
        expect(placementAllocate(coefsOf(a['coefs'] as List)), a['out']);
      }
    });

    for (final s in v['sequences'] as List) {
      test('sequence ${s['name']}', () {
        final coefs = s['name'] == 'skip_after_one'
            ? [('svt', 6), ('phy', 5), ('math', 5)]
            : [('svt', 6), ('phy', 5), ('math', 5), ('ar', 3), ('fr', 2)];
        final pl = Placement(coefs, bank);
        final answers = [for (final a in s['answers'] as List) a as bool];
        final asked = s['asked'] as List;
        for (var i = 0; i < asked.length; i++) {
          final q = pl.next()!;
          expect(q.id, asked[i]['id'], reason: 'q $i');
          if (asked[i]['subject'] != null) expect(q.subject, asked[i]['subject']);
          pl.record(q, answers[i]);
        }
        if (s['name'] == 'skip_after_one') {
          pl.skip();
          expect(pl.next(), isNull);
        }
        expect(pl.done(), s['done']);
        final r = pl.result();
        final want = s['result'] as Map;
        expect(r.keys.toSet(), want.keys.toSet());
        want.forEach((k, w) => near(r[k], w, 'result $k'));
      });
    }

    test('apply + recheck', () {
      for (final a in v['apply'] as List) {
        final st = statesOf(a['in'] as Map<String, dynamic>);
        applyPlacement(st, ['A', 'B', 'C', 'D'], dbl(a['theta']), 1100, recheck: a['recheck'] as bool);
        (a['out'] as Map).forEach((k, w) {
          near(st[k]!.theta, w[0], 'theta $k');
          near(st[k]!.n, w[1], 'n $k');
          expect(st[k]!.lastDay, w[2]);
        });
      }
      for (final r in v['recheck'] as List) {
        final last = r['last'] == null ? null : ((r['last'][0] as num).toInt(), (r['last'][1] as num).toInt());
        expect(recheckAllowed(last, ((r['today'][0] as num).toInt(), (r['today'][1] as num).toInt())), r['allowed']);
      }
    });
  });

  group('daily5.json (+ games, recap, notes)', () {
    final v = loadVector('daily5.json');
    final fx = v['fixture'] as Map<String, dynamic>;

    test('fill', () {
      final ctx = ctxOf(fx);
      final fill = ctx.daily5Fill();
      final want = v['fill'] as List;
      expect([for (final f in fill) f.id], [for (final w in want) w['id']]);
      expect([for (final f in fill) f.kind], [for (final w in want) w['kind']]);
      for (var i = 0; i < want.length; i++) {
        near(fill[i].p, want[i]['p'], 'fill $i');
      }
    });

    for (final c in v['cases'] as List) {
      test('daily5 ${c['name']}', () {
        final ctx = ctxOf(fx);
        final extra = {for (final e in c['extra_items'] as List) e['id'] as String: itemOf(e as Map<String, dynamic>)};
        final cands = [for (final id in c['candidates'] as List) ctx.items[id] ?? extra[id]!];
        final kw = c['kw'] as Map<String, dynamic>;
        final fill = [
          for (final f in (kw['fill'] as List? ?? const []))
            (id: f['id'] as String, kind: f['kind'] as String, p: dbl(f['p'])),
        ];
        final out = daily5Select(cands, ctx.states, ctx.today,
            weak: ctx.weakSkills(),
            bacW: {for (final s in 'ABCDEF'.split('')) s: ctx.bacW(s)},
            prior: ctx.prior,
            minP: (kw['min_p'] as num?)?.toDouble(),
            fill: fill);
        expect(out, c['out']);
      });
    }

    test('games, recap, notes', () {
      final ctx = ctxOf(fx);
      for (final g in v['games'] as List) {
        final pool = [for (final id in g['pool'] as List) ctx.items[id]!];
        expect(orderGamePool(pool, ctx.states, prior: ctx.prior), g['out']);
      }
      final after = statesOf(v['recap_states'] as Map<String, dynamic>);
      for (final r in v['recaps'] as List) {
        final ans = [
          for (final a in r['answers'] as List) RecapAnswer(skill: a['skill'] as String?, correct: a['correct'] as bool),
        ];
        expect(recapLine(ans, after, ['A', 'B', 'C', 'D']).toJson(), r['out']);
      }
      for (final n in v['notes'] as List) {
        final inp = n['in'] as Map<String, dynamic>;
        final got = pickNote(1100,
            notesLog: [for (final l in inp['notes_log'] as List) NoteLog.fromJson(l as List)],
            solidToday: (inp['solid_today'] as List? ?? const []).cast<String>(),
            mcHistory: {
              for (final e in ((inp['mc_history'] as Map?) ?? const {}).entries)
                e.key as String: McHistory.fromJson(e.value as Map<String, dynamic>),
            },
            struggling: inp['struggling'] as bool? ?? false,
            stream: inp['stream'] as String?);
        final want = n['out'] as Map?;
        expect(got == null ? null : {'key': got.key, 'param': got.param}, want, reason: n['name'] as String);
      }
    });
  });
}
