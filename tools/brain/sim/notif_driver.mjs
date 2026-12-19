// Brain sim stage 3b driver (BRAIN_SIM_REPORT.md section 11). Runs the REAL kl-push planners (planner.js rules_v1,
// brain_planner.js brain_v1, variants.js pickTexts at send time) for simulated students. Back-off = SQL 153 notif_close_day (closeDay).
// Protocol: one JSON request per stdin line (one simulated day), one JSON answer per stdout line. Pure: no clock, no
// Math.random (the open model uses hash32 of student + day + kind). Simulated students only (anonymous ids).
//
// request: {day: 'YYYY-MM-DD', students: [facts], hints_a: {u: hint}, hints_b: {u: hint}}
//   facts: {u, chosen, ema, days_inactive, streak, did_d5, nb_sub, bell, studies, minute}
// bandit rows (the nightly job's `notif` input): one group per kind + form ('study.streak'), sends / opens per variant
// modes:  rules   = rules_v1 (sends rules_v1's rows)
//         shadow  = rules_v1 sends; brain_v1 with hints_b is planned and diffed (planDiff) only
//         brain_a = brain_v1 with the all-shadow night's hints (m / due / idle)
//         brain_b = brain_v1 with the all-auto night's hints (+ gentle / w when those models are live)
import { readFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { planDay as rulesPlanDay, channelWindow, fmt, hm, isAllowed, fromSql, hash32, addDays }
  from '../../../backend/workers/kl-push/planner.js';
import { planDay as brainPlanDay, planDiff, hintedStudent, cleanHint, MOVE_MAX_MIN }
  from '../../../backend/workers/kl-push/brain_planner.js';
import { pickTexts } from '../../../backend/workers/kl-push/variants.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const DATA = join(HERE, '..', '..', 'autopilot', 'data');
const load = (f) => JSON.parse(readFileSync(join(DATA, f), 'utf8'));
const CAL = load('calendar_2026_27.json');
const MAGHRIB = load('maghrib_algiers_2026_27.json');
const RAMADAN = load('ramadan.json');
const NB = load('nb_schedule.json');

// --- windows: the SAME rule as tools/autopilot/notif_day_sim.mjs (copied: importing it would run that script)
const dow = (day) => new Date(`${day}T12:00:00Z`).getUTCDay();
const inRange = (day, a, b) => day >= a && day <= b;
const ramadan = (day) => RAMADAN.enabled !== false && inRange(day, RAMADAN.from, RAMADAN.to);
function freeDay(day) {
  for (const p of CAL.periods) if (p.kind === 'holiday' && inRange(day, p.from, p.to)) return p.id;
  for (const d of CAL.days) if (d.kind === 'public_holiday' && d.date === day) return d.id;
  return null;
}
function quiet(day, m) {
  const r = ramadan(day);
  const night = r ? hm(RAMADAN.night_quiet_from, 1320) : 1320;
  if (m < 420 || m >= night) return 'night';
  const wd = dow(day);
  if ([0, 1, 2, 3, 4].includes(wd) && !freeDay(day)) {
    const end = wd === 2 ? 720 : 1020;
    if (m >= 480 && m < end) return 'school';
  }
  const mg = hm(MAGHRIB.days[day]);
  const [before, after] = r ? [RAMADAN.maghrib_quiet_before, RAMADAN.maghrib_quiet_after] : [30, 30];
  if (mg != null && m >= mg - before && m < mg + after) return 'maghrib';
  return null;
}
function dayType(day) {
  const wd = dow(day);
  if (freeDay(day)) return 'holiday';
  if (wd === 5) return 'fri';
  if (wd === 6) return 'sat';
  if (wd === 2) return 'tue';
  return 'school';
}
function windowsFor(day) {
  const allowed = [];
  let start = null;
  for (let m = 0; m <= 1440; m++) {
    const ok = m < 1440 && quiet(day, m) == null;
    if (ok && start == null) start = m;
    if (!ok && start != null) { allowed.push([start, m]); start = null; }
  }
  const r = ramadan(day);
  const cw = r ? [hm(RAMADAN.channel_window.from), hm(RAMADAN.channel_window.to)] : channelWindow(dayType(day), false);
  return { day_type: dayType(day), ramadan: r, allowed, night_from: r ? hm(RAMADAN.night_quiet_from, 1320) : 1320, channels: cw };
}
const WD = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];
function nbStart(day) {
  if (ramadan(day)) return hm(RAMADAN.nb_start);
  const md = day.slice(5);
  for (const s of NB.seasons || []) if (md >= s.from && md <= s.to) return hm(s.start);
  return hm(NB.start);
}
function nbGames(day) {
  if (!NB.enabled || NB.rotation[WD[dow(day)]] == null) return [];
  return [{ id: `nb-${day}`, starts_at: Date.parse(`${day}T${fmt(nbStart(day))}:00+01:00`), streams: NB.streams }];
}

// --- open model (stated in the report): hash-based uniforms, same draw in every mode (common random numbers)
const u01 = (key) => hash32(key) / 4294967296;
const variantFactor = (id) => 0.6 + 0.8 * u01(`vf|${id}`); // hidden per-variant appeal, 0.6 .. 1.4
function studyOpen(f, day, minute, variant) {
  let p;
  if (!f.studies) p = 0.05;
  else if (minute <= f.minute && f.minute - minute <= 60) p = 0.40;
  else p = 0.15;
  return u01(`open|${f.u}|${day}|study`) < Math.min(0.95, p * variantFactor(variant || 'none'));
}

// SQL 153 notif_close_day (the 00:10 close), mirrored: budget sends of the day -> engaged (opened / studied within 2 h /
// studied that day) resets; else ignored + 1, 2 ignored -> pause 3 days (counter back to 0), 1 more after the pause ->
// stopped; comeback sends step the ladder; studied that day (with or without a push) clears everything.
function closeDay(state, sends, studied, day) {
  const s = { ignored_in_row: 0, paused_until: null, stopped_on: null, fresh_start_on: null, ladder_step: 0, ...(state || {}) };
  if (sends.length) {
    const engaged = sends.some((x) => x.opened || x.studied_2h) || studied;
    if (engaged) Object.assign(s, { ignored_in_row: 0, paused_until: null, stopped_on: null, ladder_step: studied ? 0 : s.ladder_step });
    else {
      s.ignored_in_row += 1;
      if (!s.stopped_on && s.paused_until && s.paused_until < addDays(day, 1) && s.ignored_in_row >= 1) s.stopped_on = day;
      else if (!s.stopped_on && !s.paused_until && s.ignored_in_row >= 2) Object.assign(s, { paused_until: addDays(day, 3), ignored_in_row: 0 });
    }
    if (sends.some((x) => x.form === 'fresh_start')) s.fresh_start_on = day;
    if (sends.some((x) => x.form === 'comeback' || x.form === 'comeback_q')) s.ladder_step = Math.min(s.ladder_step + 1, 4);
  }
  if (studied) Object.assign(s, { ladder_step: 0, ignored_in_row: 0, paused_until: null, stopped_on: null });
  return s;
}

const MODES = ['rules', 'shadow', 'brain_a', 'brain_b'];
const state = Object.fromEntries(MODES.map((m) => [m, { backoff: {}, recent: {} }]));
const key = (r) => `${r.u}|${r.kind}|${r.seq}`;

function studentInput(f, st) {
  return {
    u: f.u, v3: true, legacy: false, stream: 'm',
    prefs: { study: true, channels: true, nb: true, challenges: true, announcements: true, paused: false },
    study_minute: Number.isInteger(f.chosen) ? f.chosen : -1,
    study_minute_ema: Number.isInteger(f.ema) ? f.ema : null,
    days_inactive: f.days_inactive, studied_today: false, streak: f.streak, did_daily5_before: !!f.did_d5,
    backoff: st.backoff[f.u] || {}, nb_sub: f.nb_sub ? 'every' : null, bell_channels: f.bell ? 2 : 0,
    broadcast_id: null, already: { study: 0, channels: 0, broadcast: 0 }, due: null, q_stat: null,
  };
}

function runDay(req) {
  const day = req.day;
  const w = windowsFor(day);
  const A = fromSql(w.allowed);
  const games = nbGames(day);
  const nb = games.length ? { start: nbStart(day), before: nbStart(day) - 10 } : null;
  const facts = Object.fromEntries(req.students.map((f) => [f.u, f]));
  const hints = { rules: {}, shadow: {}, brain_a: req.hints_a || {}, brain_b: req.hints_b || {} };
  const answer = { day, modes: {}, nb: nb ? [nb.before, nb.start] : null, quiet_ref: w.allowed };
  for (const mode of MODES) {
    const st = state[mode];
    const input = { day, day_type: w.day_type, ramadan: w.ramadan, windows: w, nb_games: games, cfg: {},
      students: req.students.map((f) => studentInput(f, st)) };
    const clean = {};
    for (const [u, h] of Object.entries(hints[mode])) { const c = cleanHint(h); if (c) clean[u] = c; }
    const base = rulesPlanDay(input);
    let plan = base;
    let diff = null;
    if (mode === 'brain_a' || mode === 'brain_b') plan = brainPlanDay(input, clean);
    if (mode === 'shadow') {
      const sh = {};
      for (const [u, h] of Object.entries(req.hints_b || {})) { const c = cleanHint(h); if (c) sh[u] = c; }
      diff = planDiff(base, brainPlanDay(input, sh), sh);
    }
    const baseRows = new Map(base.rows.map((r) => [key(r), r]));
    const per = {};
    const variants = {};
    const checks = { quiet: 0, unasked_over: 0, nb_wrong: 0, nb_gap: 0, added: 0, ema_move_over: 0, ema_moves: 0,
      ema_set: 0, moved_rows: 0, moved_max: 0, gentle_form: 0, vw_rows: 0, brain_no_extra: 0 };
    for (const s of input.students) {
      const f = facts[s.u];
      const rows = plan.rows.filter((r) => r.u === s.u);
      const unasked = rows.filter((r) => r.kind === 'study' || r.kind === 'channels' || r.kind === 'broadcast').length;
      if (unasked > 2) checks.unasked_over++;
      for (const r of rows) if (!isAllowed(A, r.minute)) checks.quiet++;
      const nbr = rows.filter((r) => r.kind === 'nb').map((r) => r.minute);
      if (nbr.length && (!nb || nbr[0] !== nb.before || nbr[1] !== nb.start)) checks.nb_wrong++;
      if (f.nb_sub && nb && isAllowed(A, nb.before) && isAllowed(A, nb.start) && nbr.length !== 2) checks.nb_wrong++;
      const sr = rows.find((r) => r.kind === 'study');
      if (sr && nbr.some((m) => Math.abs(m - sr.minute) < 20)) checks.nb_gap++;
      for (const r of rows) {
        const b = baseRows.get(key(r));
        if (!b) { checks.added++; continue; }
        if (b.minute !== r.minute) { checks.moved_rows++; checks.moved_max = Math.max(checks.moved_max, Math.abs(b.minute - r.minute)); }
        if (b.form !== r.form) checks.gentle_form++;
        if (r.params?.vw) checks.vw_rows++;
      }
      const h = clean[s.u];
      if (h && (mode === 'brain_a' || mode === 'brain_b')) {
        const hs = hintedStudent(s, h);
        if (s.study_minute_ema == null && hs.study_minute_ema != null) checks.ema_set++;
        else if (s.study_minute_ema != null && hs.study_minute_ema !== s.study_minute_ema) {
          checks.ema_moves++;
          if (Math.abs(hs.study_minute_ema - s.study_minute_ema) > MOVE_MAX_MIN) checks.ema_move_over++;
        }
      }
      // send time: the real variant choice (variants.js pickTexts, brain weights only on brain rows)
      const sends = [];
      const closeRows = [];
      let lateSkip = 0;
      for (const r of rows) {
        // SQL 153 notif_due: a study push is not sent when the student already studied today (before its minute)
        if (r.kind === 'study' && f.studies && f.minute <= r.minute) { lateSkip++; continue; }
        const recent = st.recent[s.u] || [];
        const send = { kind: r.kind, form: r.form, params: r.params || {}, u: s.u, day, recent_variants: recent,
          channels: ['m-maths'] };
        const pick = r.kind === 'study' ? pickTexts(send, ['ar']) : null;
        const vid = pick ? pick.variant_id : null;
        let opened = false;
        if (r.kind === 'study') {
          opened = studyOpen(f, day, r.minute, vid);
          const studied2h = !!(f.studies && f.minute >= r.minute && f.minute - r.minute <= 120);
          closeRows.push({ opened, studied_2h: studied2h, form: r.form });
          if (vid) {
            st.recent[s.u] = [vid, ...recent].slice(0, 10);
            const v = variants[vid] || (variants[vid] = { kind: vid.split('.').slice(0, 2).join('.'), variant: vid, sent: 0, opened: 0 });
            v.sent++;
            v.opened += opened ? 1 : 0;
          }
        } else if (r.kind === 'channels') {
          opened = u01(`open|${s.u}|${day}|channels`) < 0.2;
          closeRows.push({ opened, studied_2h: false, form: null });
        }
        sends.push({ kind: r.kind, form: r.form || null, minute: r.minute, variant: vid, opened,
          vw: r.params?.vw ? 1 : 0 });
      }
      st.backoff[s.u] = closeDay(st.backoff[s.u], closeRows, !!f.studies, day);
      per[s.u] = { sends, unasked, late_skip: lateSkip,
        skips: plan.skips.filter((x) => x.u === s.u).map((x) => `${x.kind}:${x.reason}`) };
    }
    checks.brain_no_extra = plan.skips.filter((x) => x.reason === 'brain_no_extra').length;
    answer.modes[mode] = { per, checks, variants: Object.values(variants), alerts: plan.alerts, diff };
  }
  return answer;
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  if (!line.trim()) return;
  const req = JSON.parse(line);
  process.stdout.write(`${JSON.stringify(runDay(req))}\n`);
});

