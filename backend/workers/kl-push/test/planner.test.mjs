// Notifications V2 planner rules_v1 (planner.js): pure, deterministic. node --test test/
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  planDay, studyForm, studyMinute, nextBackoff, decideChallenge, chooseVariant, fillText, variedIndex, hash32,
  nextAllowed, prevAllowed, isAllowed, channelWindow, nbGameFor, nbStartSkip, allowedMinutes, rules_v1, algiersOf, fromSql,
} from '../planner.js';
import { CATALOG } from '../variants.js';

const U1 = '11111111-1111-4111-8111-111111111111';
const U2 = '22222222-2222-4222-8222-222222222222';
// Windows as SQL 153 notif_day_windows gives them: [from, to) minutes. School day: 07:00-07:59, 17:00-17:19, 17:50-21:59
const SCHOOL = { allowed: [[420, 480], [1020, 1040], [1070, 1320]], night_from: 1320 };
const RAMADAN = { allowed: [[420, 480], [720, 1080], [1140, 1410]], night_from: 1410, channels: [1320, 1395] };
const IN = (w) => ({ ...w, allowed: fromSql(w.allowed) }); // inclusive, as inside the planner
const student = (o = {}) => ({
  u: U1, v3: true, legacy: false, stream: 'se',
  prefs: { study: true, channels: true, nb: true, challenges: true, announcements: true, paused: false },
  study_minute: null, study_minute_ema: null, days_inactive: 1, studied_today: false, streak: 4, did_daily5_before: true,
  backoff: { ignored_in_row: 0, paused_until: null, stopped_on: null, fresh_start_on: null, ladder_step: 0 },
  nb_sub: 'every', bell_channels: 2, broadcast_id: null, already: { study: 0, channels: 0, broadcast: 0 }, ...o,
});
const game = (day, hhmm, streams = ['se', 'm', 'mtm']) => ({ id: `nb-${day}`, starts_at: Date.parse(`${day}T${hhmm}:00+01:00`), streams });
const input = (students, o = {}) => ({ day: '2026-12-13', day_type: 'school', ramadan: false, windows: SCHOOL,
  nb_games: [game('2026-12-13', '20:30')], cfg: {}, students, ...o });

test('helpers: SQL [from, to) -> inclusive, next/prev allowed, Algiers time', () => {
  const A = fromSql(SCHOOL.allowed);
  assert.deepEqual(A[2], [1070, 1319]);
  assert.equal(isAllowed(A, 1039), true);
  assert.equal(isAllowed(A, 1040), false);
  assert.equal(nextAllowed(A, 1045), 1070);
  assert.equal(nextAllowed(A, 1300, 1290), null);
  assert.equal(prevAllowed(A, 1060), 1039);
  assert.deepEqual(algiersOf('2026-12-13T19:30:00Z'), { day: '2026-12-13', minute: 20 * 60 + 30 });
  assert.equal(allowedMinutes([[10, 12], [20, 21]], 11, 20).join(','), '11,12,20');
});

test('channel windows of the decisions', () => {
  assert.deepEqual(channelWindow('school', false), [1025, 1140]); // 17:05-19:00
  for (const t of ['tue', 'fri', 'sat', 'holiday']) assert.deepEqual(channelWindow(t, false), [780, 1020]); // 13:00-17:00
  assert.deepEqual(channelWindow('school', true), [1320, 1395]); // Ramadan 22:00-23:15
});

test('budget: at most 2 unasked a day (study 1 + channels 1), NB extra; never in quiet time', () => {
  const out = planDay(input([student()]));
  const kinds = out.rows.map((r) => `${r.kind}:${r.form || ''}`);
  assert.deepEqual(kinds.sort(), ['channels:', 'nb:nb_before', 'nb:nb_start', 'study:streak']);
  for (const r of out.rows) assert.ok(isAllowed(fromSql(SCHOOL.allowed), r.minute), `${r.kind} at ${r.minute} is quiet`);
  const unasked = out.rows.filter((r) => ['study', 'channels', 'broadcast'].includes(r.kind));
  assert.ok(unasked.length <= 2);
  const [a, b] = unasked.map((r) => r.minute);
  assert.ok(Math.abs(a - b) >= 60, 'gap 60 min');
  // channels inside 17:05-19:00
  const ch = out.rows.find((r) => r.kind === 'channels');
  assert.ok(ch.minute >= 1025 && ch.minute <= 1140);
});

test('NB: exactly start-10 and start; study never within 20 min of them', () => {
  const s = student({ study_minute: 20 * 60 + 25 }); // chose 20:25 = between the two NB pushes
  const out = planDay(input([s]));
  const nb = out.rows.filter((r) => r.kind === 'nb');
  assert.deepEqual(nb.map((r) => r.minute), [1220, 1230]);
  assert.equal(nb[0].exact_at, '2026-12-13T19:20:00.000Z');
  assert.equal(nb[1].exact_at, '2026-12-13T19:30:00.000Z');
  const st = out.rows.find((r) => r.kind === 'study');
  assert.ok(st.minute <= 1200 || st.minute >= 1250, `study ${st.minute}`);
  // no NB rows when the switch is off, no subscription, legacy-only phone, or no game today (Friday)
  for (const o of [{ prefs: { nb: false } }, { nb_sub: null }, { v3: false, legacy: true }]) {
    assert.equal(planDay(input([student(o)])).rows.some((r) => r.kind === 'nb'), false);
  }
  assert.equal(planDay(input([student()], { nb_games: [] })).rows.some((r) => r.kind === 'nb'), false);
});

test('NB in quiet time (summer season wrong): not planned + alert (the failing check)', () => {
  const out = planDay(input([student()], { windows: { allowed: [[420, 1200], [1260, 1320]], night_from: 1320 } }));
  assert.equal(out.rows.some((r) => r.kind === 'nb'), false);
  assert.deepEqual(out.alerts, ['nb_quiet']);
});

test('study minute: chosen time -> average -> default; moved to the next allowed minute', () => {
  const w = { ...IN(SCHOOL), day_type: 'school' };
  assert.deepEqual(studyMinute(student({ study_minute: 1050 }), '2026-12-13', w, null), { minute: 1070, source: 'chosen' }); // Maghrib -> after
  assert.equal(studyMinute(student({ study_minute_ema: 1185 }), '2026-12-13', w, null).minute, 1185);
  const d = studyMinute(student(), '2026-12-13', w, null);
  assert.equal(d.source, 'default');
  assert.ok(d.minute >= 1170 && d.minute < 1180); // 19:30 + varied 0..9
  assert.equal(studyMinute(student({ study_minute: 1315 }), '2026-12-13', w, null).minute, 1304); // 15 min before night
});

test('varied minute: stable per (student, day), different across days and students', () => {
  assert.equal(variedIndex(U1, '2026-12-13', 'channels', 116), variedIndex(U1, '2026-12-13', 'channels', 116));
  const days = new Set(Array.from({ length: 10 }, (_, i) => variedIndex(U1, `2026-12-${10 + i}`, 'channels', 116)));
  assert.ok(days.size >= 7);
  assert.notEqual(variedIndex(U1, '2026-12-13', 'channels', 116), variedIndex(U2, '2026-12-13', 'channels', 116));
  assert.equal(hash32('a'), hash32('a'));
});

test('study form + never on a day already studied', () => {
  const d = '2026-12-13';
  assert.deepEqual(studyForm(student({ studied_today: true }), d), { skip: 'studied' });
  assert.equal(studyForm(student(), d).form, 'streak');
  assert.equal(studyForm(student({ streak: 1 }), d).form, 'daily5');
  assert.equal(studyForm(student({ streak: 0, did_daily5_before: false }), d).form, 'regular');
  assert.equal(studyForm(student({ days_inactive: 3 }), d).skip, 'ladder_day');
  assert.equal(studyForm(student({ days_inactive: 4 }), d).form, 'comeback');
  assert.equal(studyForm(student({ days_inactive: 4, q_stat: { id: 9, n: 40, n_wrong: 7 } }), d).form, 'comeback_q');
  assert.equal(studyForm(student({ days_inactive: 4, q_stat: { id: 9, n: 12, n_wrong: 7 } }), d).form, 'comeback'); // < 30 answers
  assert.equal(studyForm(student({ days_inactive: 14, backoff: { ladder_step: 4 } }), d).skip, 'ladder_done');
  assert.equal(studyForm(student({ backoff: { paused_until: '2026-12-14' } }), d).skip, 'backoff_paused');
  assert.equal(studyForm(student({ backoff: { stopped_on: '2026-12-01' } }), d).skip, 'backoff_stopped');
  assert.equal(studyForm(student({ backoff: { stopped_on: '2026-11-13' } }), d).form, 'fresh_start'); // 30 days later
  assert.equal(studyForm(student({ backoff: { stopped_on: '2026-11-13', fresh_start_on: '2026-12-13' } }), d).skip, 'backoff_stopped');
  const out = planDay(input([student({ studied_today: true })]));
  assert.equal(out.rows.some((r) => r.kind === 'study'), false);
  assert.deepEqual(out.skips.find((s) => s.kind === 'study'), { u: U1, kind: 'study', reason: 'studied' });
});

test('legacy 1.4.0 phone: only study/comeback, nothing else', () => {
  const legacy = student({ v3: false, legacy: true, days_inactive: 2 });
  const out = planDay(input([legacy]));
  assert.deepEqual(out.rows.map((r) => `${r.kind}:${r.form}`), ['study:comeback']);
  assert.equal(planDay(input([student({ v3: false, legacy: true })])).rows.length, 0); // active: no comeback
  assert.equal(planDay(input([student({ v3: false, legacy: true, days_inactive: 2, legacy_off: true })])).rows.length, 0); // 1.4.0 reminders off
});

test('broadcast takes a free slot: then study OR channels; budget full = nothing more', () => {
  const out = planDay(input([student({ bc: [42] })]));
  const unasked = out.rows.filter((r) => ['study', 'channels'].includes(r.kind));
  assert.deepEqual(unasked.map((r) => r.kind), ['study']); // priority broadcast > study > channels
  const full = planDay(input([student({ already: { study: 0, channels: 1, broadcast: 1 } })]));
  assert.equal(full.rows.filter((r) => ['study', 'channels'].includes(r.kind)).length, 0);
});

test('switches independent; pause week and notif_perm=false = nothing', () => {
  const off = planDay(input([student({ prefs: { channels: false } })]));
  assert.ok(off.rows.some((r) => r.kind === 'study'));
  assert.equal(off.rows.some((r) => r.kind === 'channels'), false);
  assert.equal(planDay(input([student({ prefs: { paused: true } })])).rows.length, 0);
  assert.equal(planDay(input([student({ perm: false })])).rows.length, 0);
  assert.equal(planDay(input([student({ bell_channels: 0 })])).rows.some((r) => r.kind === 'channels'), false);
});

test('Ramadan: study + channels inside 22:00-23:15, 60 min apart', () => {
  const out = planDay(input([student({ nb_sub: null })], { day: '2027-02-15', ramadan: true, windows: RAMADAN, nb_games: [] }));
  const st = out.rows.find((r) => r.kind === 'study');
  const ch = out.rows.find((r) => r.kind === 'channels');
  assert.ok(st.minute >= 1320 && st.minute < 1395, `study ${st.minute}`);
  assert.ok(ch.minute >= 1320 && ch.minute < 1395, `channels ${ch.minute}`);
  assert.ok(Math.abs(st.minute - ch.minute) >= 60);
});

test('back-off: 2 ignored -> pause 3 days; then 1 more -> stopped; opened resets; dismissed = ignored', () => {
  let s = {};
  s = nextBackoff(s, { sent: true }, '2026-12-01');
  assert.equal(s.ignored_in_row, 1);
  s = nextBackoff(s, { sent: true, opened: true, dismissed: true }, '2026-12-02'); // dismiss counts as ignored
  assert.equal(s.paused_until, '2026-12-05');
  s = nextBackoff(s, { sent: true }, '2026-12-06');
  assert.equal(s.stopped_on, '2026-12-06');
  const r = nextBackoff({ ignored_in_row: 1 }, { sent: true, studied_2h: true }, '2026-12-03');
  assert.equal(r.ignored_in_row, 0);
  assert.deepEqual(nextBackoff({ ignored_in_row: 1 }, { sent: false }, '2026-12-03').ignored_in_row, 1);
});

test('challenge results: 3 single, then one group 60 min later; quiet = held; > 12 h = expired', () => {
  const allowed = [[420, 1320]];
  assert.deepEqual(decideChallenge({ singles_today: 0, now_minute: 900, allowed }), { action: 'send', seq: 1, minute: 900 });
  assert.equal(decideChallenge({ singles_today: 2, now_minute: 900, allowed }).seq, 3);
  assert.deepEqual(decideChallenge({ singles_today: 3, now_minute: 900, allowed, last_single_minute: 880 }), { action: 'hold', seq: 4, minute: 940 });
  assert.equal(decideChallenge({ singles_today: 3, group_pending: true, now_minute: 900, allowed }).action, 'merge');
  assert.equal(decideChallenge({ singles_today: 3, group_sent: true, now_minute: 900, allowed }).reason, 'cap');
  assert.deepEqual(decideChallenge({ singles_today: 0, now_minute: 400, allowed }), { action: 'hold', seq: 1, minute: 420 });
  assert.equal(decideChallenge({ singles_today: 0, now_minute: 1330, allowed }).action, 'hold_next_day');
  assert.equal(decideChallenge({ singles_today: 0, now_minute: 60, allowed: [[900, 1001]] }).action, 'expire');
  assert.equal(decideChallenge({ switch_off: true, now_minute: 60, allowed }).action, 'skip');
});

test('variants: never the same text two days in a row; missing params never sent', () => {
  const V = CATALOG.variants;
  let recent = [];
  for (let d = 1; d <= 20; d++) {
    const v = chooseVariant({ kind: 'study', form: 'daily5', params: {}, recent, seed: `${U1}|2026-12-${String(d).padStart(2, '0')}` }, V);
    if (recent.length) assert.notEqual(v.id, recent[0]);
    recent = [v.id, ...recent].slice(0, 7);
  }
  assert.equal(chooseVariant({ kind: 'study', form: 'streak', params: {}, recent: [], seed: 'x' }, V), null);
  assert.equal(fillText('A {streak} b', { streak: 4 }), 'A 4 b');
  assert.equal(fillText('A {streak}', {}), null);
  assert.equal(fillText('Hi {name}', { name: 'x' }), null);
});

test('NB start skipped when the 10-min push was opened or the student is in the lobby; interface object', () => {
  assert.equal(nbStartSkip({ nb_before_opened: true }), true);
  assert.equal(nbStartSkip({ in_lobby: true }), true);
  assert.equal(nbStartSkip({}), false);
  assert.equal(nbGameFor([game('2026-12-13', '20:30', ['m'])], 'se', '2026-12-13'), null);
  assert.equal(rules_v1.id, 'rules_v1');
  assert.equal(typeof rules_v1.planDay, 'function');
  assert.equal(typeof rules_v1.chooseVariant, 'function');
});
