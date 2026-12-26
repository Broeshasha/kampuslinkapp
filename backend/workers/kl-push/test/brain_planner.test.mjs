// Brain V1 stage 3b: NotificationPlanner brain_v1 (brain_planner.js) + its wiring in v2.js. node --test test/
// brain_v1 wraps rules_v1: every Notifications V2 rule must still hold; no hint = rules_v1 exactly; shadow sends
// exactly what rules_v1 sends.
import test from 'node:test';
import assert from 'node:assert/strict';
import { planDay as rulesPlanDay, studyMinute, chooseVariant, usableVariants, fromSql, isAllowed, hash32, fillText } from '../planner.js';
import {
  planDay, chooseVariantBrain, cleanHint, hintMap, hintedStudent, plannerMode, variantShares, planDiff, brainSummaryLine, brainNightLine,
  MOVE_MAX_MIN, VARIANT_FLOOR,
} from '../brain_planner.js';
import { planStep, v2Tick } from '../v2.js';
import { CATALOG, pickTexts } from '../variants.js';

const SCHOOL = { allowed: [[420, 480], [1020, 1040], [1070, 1320]], night_from: 1320 };
const FREE = { allowed: [[540, 720], [780, 1320]], night_from: 1320, day_type: 'sat' };
const RAMADAN = { allowed: [[420, 480], [720, 1080], [1140, 1410]], night_from: 1410, channels: [1320, 1395] };
const uid = (i) => `${String(i).padStart(8, '0')}-1111-4111-8111-111111111111`;
const student = (i, o = {}) => ({
  u: uid(i), v3: true, legacy: false, stream: 'se',
  prefs: { study: true, channels: true, nb: true, challenges: true, announcements: true, paused: false },
  study_minute: null, study_minute_ema: null, days_inactive: 1, studied_today: false, streak: 4, did_daily5_before: true,
  backoff: { ignored_in_row: 0, paused_until: null, stopped_on: null, fresh_start_on: null, ladder_step: 0 },
  nb_sub: 'every', bell_channels: 2, broadcast_id: null, already: { study: 0, channels: 0, broadcast: 0 }, ...o,
});
const game = (day, hhmm) => ({ id: `nb-${day}`, starts_at: Date.parse(`${day}T${hhmm}:00+01:00`), streams: ['se', 'm', 'mtm'] });
const input = (students, o = {}) => ({ day: '2026-12-13', day_type: 'school', ramadan: false, windows: SCHOOL,
  nb_games: [game('2026-12-13', '20:30')], cfg: {}, students, ...o });

// a varied population: chosen times, learned times, comebacks, streaks, legacy 1.4.0, broadcasts, already-sent ...
function population(n, seed = 1) {
  const out = [];
  for (let i = 0; i < n; i++) {
    const r = (k) => hash32(`${seed}|${i}|${k}`);
    const inactive = [0, 1, 1, 1, 2, 4, 7, 14, 3][r('in') % 9];
    out.push(student(i, {
      study_minute: r('ch') % 4 === 0 ? 900 + (r('m') % 500) : null,
      study_minute_ema: r('ema') % 3 === 0 ? 600 + (r('e') % 800) : null,
      days_inactive: inactive,
      streak: r('st') % 6,
      did_daily5_before: r('d5') % 2 === 0,
      legacy: r('lg') % 7 === 0,
      v3: r('lg') % 7 !== 0 || r('v3') % 2 === 0,
      nb_sub: r('nb') % 2 === 0 ? 'every' : null,
      bell_channels: r('bell') % 3,
      bc: r('bc') % 9 === 0 ? [5] : [],
      already: { study: 0, channels: r('al') % 11 === 0 ? 1 : 0, broadcast: 0 },
      due: r('due') % 4 === 0 ? r('dn') % 20 : undefined,
      q_stat: r('q') % 3 === 0 ? { id: 77, n: 40, n_wrong: 1 + (r('nw') % 9) } : null,
      backoff: { ignored_in_row: 0, paused_until: null, stopped_on: null, fresh_start_on: null, ladder_step: r('ls') % 3 },
    }));
  }
  return out;
}
const hintsFor = (students, seed = 7) => {
  const h = {};
  students.forEach((s, i) => {
    const r = (k) => hash32(`h${seed}|${i}|${k}`);
    if (r('has') % 4 === 0) return; // some students have no hint
    h[s.u] = cleanHint({
      m: r('m') % 1440, due: r('due') % 30, idle: r('idle') % 20, gentle: r('g') % 3 === 0,
      w: { 'study.streak.01': (r('w1') % 100) / 100, 'study.regular.02': (r('w2') % 100) / 100, 'channels.one.01': 0.9 },
    });
  });
  return h;
};
const strip = (o) => ({ ...o, planner: 'x' });

test('no hint = rules_v1 exactly (rows, skips, alerts), for every kind of student and day', () => {
  for (const [w, extra] of [[SCHOOL, {}], [FREE, { day_type: 'sat' }], [RAMADAN, { ramadan: true }]]) {
    const inp = input(population(300), { windows: w, ...extra });
    assert.deepEqual(strip(planDay(inp, {})), strip(rulesPlanDay(inp)));
    assert.deepEqual(strip(planDay(inp)), strip(rulesPlanDay(inp)));
    assert.equal(planDay(inp).planner, 'brain_v1');
  }
});

test('students without a hint keep exactly their rules_v1 rows when others have hints', () => {
  const pop = population(300);
  const hints = hintsFor(pop);
  const inp = input(pop);
  const a = rulesPlanDay(inp).rows.filter((r) => !hints[r.u]);
  const b = planDay(inp, hints).rows.filter((r) => !hints[r.u]);
  assert.deepEqual(b, a);
  assert.ok(Object.keys(hints).length > 100);
});

test('every Notifications V2 rule still holds under brain_v1 (3 day types x 300 students x 3 hint sets)', () => {
  for (const [w, extra] of [[SCHOOL, {}], [FREE, { day_type: 'sat' }], [RAMADAN, { ramadan: true }]]) {
    for (const seed of [1, 2, 3]) {
      const pop = population(300, seed);
      const hints = hintsFor(pop, seed);
      const inp = input(pop, { windows: w, ...extra });
      const rules = rulesPlanDay(inp);
      const out = planDay(inp, hints);
      const A = fromSql(w.allowed);
      const latest = (w.night_from ?? 1320) - 15 - 1;
      const rk = new Map(rules.rows.map((r) => [`${r.u}|${r.kind}|${r.seq}`, r]));
      const chWin = w.channels || (extra.day_type === 'sat' ? [780, 1020] : [1025, 1140]);
      for (const s of pop) {
        const mine = out.rows.filter((r) => r.u === s.u);
        const unasked = mine.filter((r) => ['study', 'channels', 'broadcast'].includes(r.kind));
        const already = s.already.study + s.already.channels + s.already.broadcast + ((s.bc || []).length ? 1 : 0);
        assert.ok(unasked.length + already <= 2 || unasked.length === 0, `max 2 unasked ${s.u}`);
        assert.ok(mine.length <= rules.rows.filter((r) => r.u === s.u).length, 'never more pushes than rules_v1');
        for (const r of mine) {
          assert.ok(rk.has(`${r.u}|${r.kind}|${r.seq}`), 'no row rules_v1 would not plan');
          assert.ok(isAllowed(A, r.minute), `quiet rule: ${r.kind} at ${r.minute}`);
          if (r.kind === 'study') assert.ok(r.minute <= latest, 'not in the last 15 min before night');
          if (r.kind === 'channels') assert.ok(r.minute >= chWin[0] && r.minute < chWin[1], 'channel window');
          if (r.kind === 'nb') assert.deepEqual({ ...r, features: undefined }, { ...rk.get(`${r.u}|${r.kind}|${r.seq}`), features: undefined }, 'NB timing = rules_v1');
          assert.ok(JSON.stringify(r.params || {}).length + JSON.stringify(r.features || {}).length < 1200, 'fits SQL 600 + 600');
        }
        const st = mine.find((r) => r.kind === 'study');
        const ch = mine.find((r) => r.kind === 'channels');
        if (st && ch) assert.ok(Math.abs(st.minute - ch.minute) >= 60, '60 min between budget pushes');
        const nb = mine.filter((r) => r.kind === 'nb');
        if (st && nb.length) assert.ok(st.minute <= nb[0].minute - 20 || st.minute >= nb[1].minute + 20, 'NB gap 20 min');
        if (st && s.study_minute != null && s.study_minute >= 0) {
          assert.equal(st.minute, rk.get(`${s.u}|study|1`).minute, 'a chosen time is never moved');
        }
        // word rules: the planned form has catalog variants; any text chosen is a catalog text with filled params
        if (st) {
          const send = { ...st, kind: 'study', day: inp.day, tokens: [] };
          const picked = pickTexts(send, ['ar', 'fr', 'en']);
          if (picked) {
            assert.ok(CATALOG.variants.some((v) => v.id === picked.variant_id && v.form === st.form));
            for (const t of Object.values(picked.texts)) assert.ok(!/\{|\}/.test(t.title + t.body), 'no raw placeholder');
          }
        }
      }
    }
  }
});

test('study minute: moves toward the usual minute by at most 30 min, never over a chosen time; due only when missing', () => {
  assert.equal(hintedStudent(student(1, { study_minute_ema: 1100 }), { m: 1200 }).study_minute_ema, 1100 + MOVE_MAX_MIN);
  assert.equal(hintedStudent(student(1, { study_minute_ema: 1100 }), { m: 1110 }).study_minute_ema, 1110);
  assert.equal(hintedStudent(student(1), { m: 1200 }).study_minute_ema, 1200);
  assert.equal(hintedStudent(student(1, { study_minute: 1150 }), { m: 1200 }).study_minute_ema, null);
  assert.equal(hintedStudent(student(1, { due: 3 }), { due: 9 }).due, 3);
  assert.equal(hintedStudent(student(1), { due: 9 }).due, 9);
  // quiet time: the usual minute 08:30 is quiet on a school day -> rules_v1's nextAllowed moves it to 17:00
  const s = student(1, { study_minute_ema: 1170 });
  const out = planDay(input([s]), { [s.u]: { m: 510 } });
  const st = out.rows.find((r) => r.kind === 'study');
  assert.ok(isAllowed(fromSql(SCHOOL.allowed), st.minute));
  assert.equal(st.minute, 1140); // 19:30 - 30 min (one day's move), allowed
});

test('gentle: a kinder form, never more pushes, the same minute', () => {
  const s1 = student(1, { streak: 5 });
  const s2 = student(2, { days_inactive: 2, q_stat: { id: 9, n: 40, n_wrong: 3 }, due: 6 });
  const inp = input([s1, s2]);
  const rules = rulesPlanDay(inp);
  const out = planDay(inp, { [s1.u]: { gentle: true }, [s2.u]: { gentle: true } });
  assert.equal(rules.rows.find((r) => r.u === s1.u && r.kind === 'study').form, 'streak');
  assert.equal(out.rows.find((r) => r.u === s1.u && r.kind === 'study').form, 'regular');
  assert.equal(rules.rows.find((r) => r.u === s2.u && r.kind === 'study').form, 'comeback_q');
  const c = out.rows.find((r) => r.u === s2.u && r.kind === 'study');
  assert.equal(c.form, 'comeback');
  assert.deepEqual(c.params, { due: 6 });
  assert.equal(out.rows.length, rules.rows.length);
  for (const r of out.rows) assert.equal(r.minute, rules.rows.find((x) => x.u === r.u && x.kind === r.kind && x.seq === r.seq).minute);
});

test('bad hints are ignored (= rules_v1 for that student)', () => {
  for (const h of [null, [], 'x', { m: 2000 }, { m: -1 }, { gentle: 'yes' }, { w: { 'bad id': 1 } }, { w: { 'study.streak.01': 4 } }]) {
    assert.equal(cleanHint(h), null, JSON.stringify(h));
  }
  assert.deepEqual(hintMap([{ u: uid(1), h: { m: 1100 } }, { u: uid(2), h: { m: 'x' } }, null, { h: {} }]), { [uid(1)]: { m: 1100 } });
  assert.equal(plannerMode(null), 'rules_v1');
  assert.equal(plannerMode({ notif_planner: 'shadow' }), 'shadow');
  assert.equal(plannerMode({ notif_planner: 'on' }), 'rules_v1');
});

test('variant weights: no weights = rules_v1 exactly; only allowed variants; the recent ban kept; each >= 10 %', () => {
  const cat = CATALOG.variants;
  for (let i = 0; i < 200; i++) {
    const ctx = { kind: 'study', form: 'regular', params: {}, recent: [], seed: `s${i}` };
    assert.equal(chooseVariantBrain(ctx, cat, null), chooseVariant(ctx, cat));
    assert.equal(chooseVariantBrain(ctx, cat, { 'nb.nb_start.01': 1 }), chooseVariant(ctx, cat)); // weights of another form
  }
  const list = usableVariants(cat, 'study', 'regular', {});
  const counts = {};
  for (let i = 0; i < 4000; i++) {
    const ctx = { kind: 'study', form: 'regular', params: {}, recent: [], seed: `x${i}` };
    const v = chooseVariantBrain(ctx, cat, { 'study.regular.01': 1, 'study.regular.02': 0, 'study.regular.03': 0 });
    assert.ok(list.some((x) => x.id === v.id));
    counts[v.id] = (counts[v.id] || 0) + 1;
  }
  for (const v of list) assert.ok((counts[v.id] || 0) / 4000 >= VARIANT_FLOOR * 0.8, `${v.id} keeps its floor`);
  assert.ok(counts['study.regular.01'] > 2000);
  // the recent ban (never the same text two days in a row) still applies
  for (let i = 0; i < 300; i++) {
    const ctx = { kind: 'study', form: 'regular', params: {}, recent: ['study.regular.01'], seed: `r${i}` };
    assert.notEqual(chooseVariantBrain(ctx, cat, { 'study.regular.01': 1 }).id, 'study.regular.01');
  }
  // a variant needing a missing param is never chosen
  for (let i = 0; i < 100; i++) {
    const ctx = { kind: 'study', form: 'comeback', params: {}, recent: [], seed: `c${i}` };
    assert.notEqual(chooseVariantBrain(ctx, cat, { 'study.comeback.02': 1 }).id, 'study.comeback.02');
  }
  const sh = variantShares(list, { 'study.regular.01': 1 });
  assert.ok(Math.abs(sh.reduce((a, b) => a + b, 0) - 1) < 1e-9);
  assert.ok(sh.every((x) => x >= VARIANT_FLOOR - 1e-9));
  assert.equal(fillText('{streak}', {}), null);
});

// ------------------------------------------------------------------ wiring in v2.js

const W = { day_type: 'school', ramadan: false, allowed: SCHOOL.allowed, channels: [1025, 1140], night_from: 1320, study_default: 1170 };
function fakes({ mode = 'rules_v1', hints = [], hintsFail = false, configFail = false, students = population(40, 5) } = {}) {
  const calls = [];
  const store = new Map();
  const box = { get: async (k) => store.get(k), set: async (k, v) => { store.set(k, v); } };
  const rpc = async (env, name, body) => {
    calls.push([name, body]);
    if (name === 'brain_worker_config') { if (configFail) throw new Error('brain_worker_config 404 x'); return { ok: true, notif_planner: mode, home_ranker: 'off', mode: 'testers' }; }
    if (name === 'brain_notif_hints_page') {
      if (hintsFail) throw new Error('brain_notif_hints_page 500');
      const after = body.p_after;
      const rows = hints.filter((h) => after == null || h.u > after).slice(0, body.p_limit);
      return { ok: true, rows, next_after: rows.length === body.p_limit ? rows[rows.length - 1].u : null };
    }
    if (name === 'notif_plan_inputs') return { students, windows: W };
    if (name === 'notif_plan_commit') return { ok: true };
    return null;
  };
  return { calls, rpc, box, store };
}
const commits = (calls) => calls.filter(([n]) => n === 'notif_plan_commit').map(([, b]) => b);
const run = async (f, mode) => planStep({}, f.rpc, f.box, { cfg: {} }, '2026-12-13', null, null, mode);

test('v2 plan step: rules_v1 = no brain call; shadow commits EXACTLY rules_v1; brain_v1 commits brain rows', async () => {
  const pop = population(40, 5);
  const hints = pop.filter((_, i) => i % 2 === 0).map((s) => ({ u: s.u, h: { m: 1300, gentle: true, w: { 'study.regular.01': 1 } } }))
    .sort((a, b) => (a.u < b.u ? -1 : 1));
  const base = fakes({ students: pop });
  await run(base, 'rules_v1');
  assert.equal(base.calls.some(([n]) => n.startsWith('brain_')), false);
  const ruled = commits(base.calls)[0];
  assert.equal(ruled.p_planner, 'rules_v1');

  const sh = fakes({ students: pop, hints });
  const r = await run(sh, 'shadow');
  assert.deepEqual(commits(sh.calls), [ruled], 'shadow sends exactly what rules_v1 sends');
  assert.ok(r.brain.diff.hinted > 0 && r.brain.diff.form > 0);
  assert.equal(sh.store.get('brain_plan:2026-12-13').mode, 'shadow');

  const on = fakes({ students: pop, hints });
  await run(on, 'brain_v1');
  const c = commits(on.calls)[0];
  assert.equal(c.p_planner, 'brain_v1');
  assert.notDeepEqual(c.p_rows.rows, ruled.p_rows.rows);
  assert.ok(c.p_rows.rows.length <= ruled.p_rows.rows.length);

  // brain_v1 without any hint row = the rules_v1 rows exactly
  const none = fakes({ students: pop, hints: [] });
  await run(none, 'brain_v1');
  assert.deepEqual(commits(none.calls)[0], ruled);

  // a hint read error = rules_v1 exactly (+ counted for the summary)
  const bad = fakes({ students: pop, hints, hintsFail: true });
  await run(bad, 'brain_v1');
  assert.deepEqual(commits(bad.calls)[0], ruled);
  assert.equal(bad.store.get('brain_plan:2026-12-13').errors, 1);
});

test('v2 hint pages: read in user-id order, many pages, only up to the plan page', async () => {
  const pop = population(30, 9).sort((a, b) => (a.u < b.u ? -1 : 1));
  const hints = pop.map((s) => ({ u: s.u, h: { gentle: true } }));
  const f = fakes({ students: pop, hints });
  const { hintReader } = await import('../v2.js');
  const rd = hintReader({}, async (env, name, body) => {
    const rows = hints.filter((h) => body.p_after == null || h.u > body.p_after).slice(0, 7);
    f.calls.push([name, body]);
    return { rows, next_after: rows.length === 7 ? rows[6].u : null };
  });
  const got = await rd.upTo(pop[9].u);
  assert.ok(Object.keys(got).length >= 10 && Object.keys(got).length < 30);
  await rd.upTo(pop[29].u);
  assert.equal(Object.keys(rd.state.hints).length, 30);
  assert.equal(rd.state.done, true);
});

test('v2 tick: the brain planner switch is read once per plan; an error = rules_v1; the 08:00 line only after shadow / brain_v1', async (t) => {
  // the 08:00 report asks GitHub and Cloudflare: a test never uses the internet
  const realFetch = globalThis.fetch;
  globalThis.fetch = async () => { throw new Error('no internet in tests'); };
  t.after(() => { globalThis.fetch = realFetch; });
  const mkEnv = (f) => ({
    OUTBOX: { idFromName: () => 'id', get: () => ({ fetch: async (u, init) => {
      const b = JSON.parse(init.body);
      if (b.op === 'meta_get') return new Response(JSON.stringify({ value: (await f.box.get(b.key)) ?? null }));
      if (b.op === 'meta_set') { await f.box.set(b.key, b.value); return new Response('{"ok":true}'); }
      return new Response('{"ok":true}');
    } }) },
  });
  const conf = { mode: 'on', cfg: {}, paused: {} };
  // 06:30: config error -> rules_v1 commit
  const f = fakes({ configFail: true });
  await v2Tick(mkEnv(f), conf, { rpc: f.rpc, nowMs: Date.parse('2026-12-13T06:30:00+01:00') });
  assert.equal(commits(f.calls)[0].p_planner, 'rules_v1');
  assert.equal(f.calls.filter(([n]) => n === 'brain_worker_config').length, 1);
  assert.equal(f.calls.some(([n]) => n === 'brain_notif_hints_page'), false);

  // 08:00 next day: no brain line after a rules_v1 day (today's summary text exactly)
  const texts = [];
  const rpc2 = (f2) => async (env, name, body) => {
    if (name === 'autopilot_alert_once') { texts.push(body.p_text); return false; }
    if (name === 'notif_watch') return { by_kind: {}, tokens: {} };
    return f2.rpc(env, name, body);
  };
  await v2Tick(mkEnv(f), conf, { rpc: rpc2(f), nowMs: Date.parse('2026-12-14T08:00:00+01:00') });
  const sum = texts.find((t) => t.startsWith('Notifications - Yesterday'));
  assert.ok(sum && !sum.includes('Brain'));

  // shadow day -> one brain line
  const pop = population(20, 3);
  const g = fakes({ mode: 'shadow', students: pop, hints: pop.map((s) => ({ u: s.u, h: { gentle: true } })).sort((a, b) => (a.u < b.u ? -1 : 1)) });
  await v2Tick(mkEnv(g), conf, { rpc: g.rpc, nowMs: Date.parse('2026-12-13T06:30:00+01:00') });
  texts.length = 0;
  await v2Tick(mkEnv(g), conf, { rpc: rpc2(g), nowMs: Date.parse('2026-12-14T08:00:00+01:00') });
  const s2 = texts.find((t) => t.startsWith('Notifications - Yesterday'));
  assert.match(s2, /\nBrain pushes \(shadow\): \d+ students with a hint; \d+ planned/);
  assert.equal(s2.split('\n').length, 2);
});

test('summary line: none for rules_v1; plain counts, no ids', () => {
  assert.equal(brainSummaryLine(null), null);
  assert.equal(brainSummaryLine({ mode: 'rules_v1', diff: {} }), null);
  const d = planDiff({ rows: [{ u: 'a', kind: 'study', seq: 1, minute: 1, form: 'streak' }] },
    { rows: [{ u: 'a', kind: 'study', seq: 1, minute: 2, form: 'regular' }] }, { a: { gentle: true } });
  const line = brainSummaryLine({ mode: 'brain_v1', diff: d, errors: 0 });
  assert.match(line, /^Brain pushes \(brain_v1\): 1 students with a hint; 1 planned, 0 same as rules_v1, 1 time moved, 1 kinder form/);
  assert.ok(!line.includes('a;'));
});

test('nightly line (stage 4): only a fresh run of the brain job, counts only', () => {
  const ok = { ok: true, night: '2027-01-10', line: 'Brain night: 4 models shadow, 0 live, 0 undo, 120 students', fields: { undo: 0 } };
  assert.equal(brainNightLine(null, ['2027-01-10']), null);
  assert.equal(brainNightLine({ ok: true, line: 'Brain night: no run yet', runs: [] }, ['2027-01-10']), null);
  assert.equal(brainNightLine(ok, ['2027-01-12', '2027-01-11']), null);
  assert.equal(brainNightLine(ok, ['2027-01-11', '2027-01-10']), ok.line);
  assert.match(brainNightLine({ ...ok, fields: { undo: 1 } }, ['2027-01-10']), /automatic undo ran/);
  assert.equal(brainNightLine({ ok: false }, ['2027-01-10']), null);
});

// advisor 19 Dec night: a brain minute in a blocked time moves EARLIER (within 1 h), rules_v1 still snaps forward
test('brain hint in a blocked time: the latest allowed minute before it; rules_v1 unchanged', () => {
  const w = { allowed: [[900, 1080], [1110, 1300]], night_from: 1320 }; // 15:00-18:00, 18:30-21:40 (Maghrib gap)
  const base = { u: 'a', study_minute: -1, study_minute_ema: 1095 };
  assert.equal(studyMinute(base, '2027-01-04', w, null).minute, 1110);              // rules_v1: forward, after the gap
  const hinted = hintedStudent({ ...base, study_minute_ema: -1 }, { m: 1095 });
  assert.equal(hinted.study_minute_brain, true);
  assert.equal(studyMinute(hinted, '2027-01-04', w, null).minute, 1080);            // brain: 18:00, before the student starts
  const far = hintedStudent({ ...base, study_minute_ema: -1 }, { m: 860 }); // nothing allowed in the hour before
  assert.equal(studyMinute(far, '2027-01-04', w, null).minute, 900);                // falls back to forward
});
