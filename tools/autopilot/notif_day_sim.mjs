// Notifications V2 day simulator (NOTIF_V2_DESIGN.md section 13). Imports the REAL planner (kl-push planner.js)
// and runs a week of day types for several student profiles; prints per student the pushes and their times,
// and the worst case per student per day. Asserts: unasked <= 2, nothing in quiet time (except the founder tests,
// not simulated), Night Battle at the exact minutes, worst case = 2 + what the student chose.
//
//   node tools/autopilot/notif_day_sim.mjs            -> prints + writes docs/claude/NOTIF_DAY_SIM.txt
//
// Windows: computed here from the same data as day_sim.py / SQL _push_quiet_reason (calendar, Maghrib, Ramadan).
// In production they come from SQL notif_day_windows(). ASSUMPTION until SQL 155 inserts the summer rows: pupils'
// summer holiday 2027-06-20..2027-09-20 (no school hours in July/August).
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { planDay, decideChallenge, channelWindow, fmt, hm, isAllowed, fromSql } from '../../backend/workers/kl-push/planner.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..', '..');
const load = (f) => JSON.parse(readFileSync(join(HERE, 'data', f), 'utf8'));
const CAL = load('calendar_2026_27.json');
const MAGHRIB = load('maghrib_algiers_2026_27.json');
const RAMADAN = load('ramadan.json');
const NB = load('nb_schedule.json');
const SUMMER = ['2027-06-20', '2027-09-20']; // assumption (see top)

const dow = (day) => new Date(`${day}T12:00:00Z`).getUTCDay(); // 0 Sun .. 6 Sat
const inRange = (day, a, b) => day >= a && day <= b;
const ramadan = (day) => RAMADAN.enabled !== false && inRange(day, RAMADAN.from, RAMADAN.to);
function freeDay(day) {
  for (const p of CAL.periods) if (p.kind === 'holiday' && inRange(day, p.from, p.to)) return p.id;
  for (const d of CAL.days) if (d.kind === 'public_holiday' && d.date === day) return d.id;
  if (inRange(day, SUMMER[0], SUMMER[1])) return 'summer (assumed)';
  return null;
}
/** SAME rule as day_sim.quiet_reason / SQL _push_quiet_reason. */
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
export function windowsFor(day) {
  const allowed = [];
  let start = null;
  for (let m = 0; m <= 1440; m++) {
    const ok = m < 1440 && quiet(day, m) == null;
    if (ok && start == null) start = m;
    if (!ok && start != null) { allowed.push([start, m]); start = null; } // [from, to) like SQL 153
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
  const m = nbStart(day);
  return [{ id: `nb-${day}`, starts_at: Date.parse(`${day}T${fmt(m)}:00+01:00`), streams: NB.streams }];
}

// ------------------------------------------------------------------ student profiles
const base = (u, o = {}) => ({
  u, v3: true, legacy: false, stream: 'se',
  prefs: { study: true, channels: true, nb: true, challenges: true, announcements: true, paused: false },
  study_minute: null, study_minute_ema: null, days_inactive: 1, studied_today: false, streak: 4, did_daily5_before: true,
  backoff: {}, nb_sub: null, bell_channels: 2, broadcast_id: null, already: { study: 0, channels: 0, broadcast: 0 }, ...o,
});
const PROFILES = [
  { name: 'chose nothing extra', s: base('00000000-0000-4000-8000-000000000001'), extras: 0 },
  { name: 'Night Battle reminder', s: base('00000000-0000-4000-8000-000000000002', { nb_sub: 'every' }), extras: 2 },
  { name: 'NB + 4 friends finish challenges', s: base('00000000-0000-4000-8000-000000000003', { nb_sub: 'every' }), extras: 6,
    challenges: ['12:10', '16:40', '19:05', '21:40'] },
  { name: 'study time 20:25 (inside NB) + NB', s: base('00000000-0000-4000-8000-000000000004', { nb_sub: 'every', study_minute: 1225 }), extras: 2 },
  { name: 'founder broadcast today', s: base('00000000-0000-4000-8000-000000000005', { broadcast_id: 42 }), extras: 0, broadcast: true },
  { name: 'inactive 4 days (comeback)', s: base('00000000-0000-4000-8000-000000000006', { days_inactive: 4, streak: 0 }), extras: 0 },
  { name: 'Play 1.4.0 phone, inactive 2 days', s: base('00000000-0000-4000-8000-000000000007', { v3: false, legacy: true, days_inactive: 2 }), extras: 0 },
];
const DAYS = [
  ['School day (Sun)', '2026-12-13'], ['Tuesday', '2026-12-15'], ['Friday (school week)', '2026-12-11'],
  ['Winter-break day (Sun)', '2026-12-27'], ['Ramadan Monday', '2027-02-15'], ['Summer Tuesday (season NB)', '2027-07-06'],
  ['Saturday', '2027-01-16'],
];

const lines = [];
const out = (s = '') => lines.push(s);
const problems = [];
const worst = {};
out('NOTIFICATIONS V2 - day simulator (tools/autopilot/notif_day_sim.mjs, planner rules_v1)');
out('Per day: the allowed windows, then per student profile the pushes with their times.');
out('U = counts in the budget of 2 (study / channels / broadcast). Extras = what the student chose (NB, challenges).');
out(`Assumption: summer holiday ${SUMMER[0]}..${SUMMER[1]} until SQL 155 adds the official rows.`);
out('');
for (const [label, day] of DAYS) {
  const w = windowsFor(day);
  const dt = dayType(day);
  const ram = ramadan(day);
  const games = nbGames(day);
  out(`=== ${label} ${day} (${dt}${ram ? ', Ramadan' : ''}) Maghrib ${MAGHRIB.days[day] || '?'}; NB ${games.length ? fmt(nbStart(day)) : 'no game'}`);
  const A = fromSql(w.allowed); // inclusive minutes
  out(`    allowed: ${A.map(([a, b]) => `${fmt(a)}-${fmt(b)}`).join(', ')}; channels window ${fmt(w.channels[0])}-${fmt(w.channels[1])} (end excluded)`);
  const plan = planDay({ day, day_type: dt, ramadan: ram, windows: w, nb_games: games, cfg: {}, students: PROFILES.map((p) => p.s) });
  if (plan.alerts.length) problems.push(`${day}: planner alerts ${plan.alerts.join(',')}`);
  for (const p of PROFILES) {
    const rows = plan.rows.filter((r) => r.u === p.s.u);
    const pushes = rows.map((r) => ({ at: r.minute, what: `${r.kind}${r.form ? `.${r.form}` : ''}`, unasked: ['study', 'channels'].includes(r.kind) }));
    if (p.broadcast) {
      // the founder's broadcast: varied minute in [start, start + 2 h] ∩ allowed, 60 min from the study push
      const st = rows.find((r) => r.kind === 'study')?.minute;
      const cand = [];
      for (let m = 17 * 60; m <= 19 * 60; m++) if (isAllowed(A, m) && (st == null || Math.abs(st - m) >= 60)) cand.push(m);
      if (cand.length) pushes.push({ at: cand[0], what: 'broadcast', unasked: true });
    }
    // challenge results (events): decideChallenge, like SQL notif_event_commit
    let singles = 0;
    let lastSingle = null;
    let group = null;
    for (const t of p.challenges || []) {
      const d = decideChallenge({ singles_today: singles, group_pending: !!group, last_single_minute: lastSingle, now_minute: hm(t), allowed: w.allowed });
      if (d.action === 'send' || d.action === 'hold') {
        if (d.seq <= 3) { singles++; lastSingle = d.minute; pushes.push({ at: d.minute, what: `challenge.single (friend at ${t})` }); }
        else { group = { at: d.minute, n: 1 }; pushes.push(group.ref = { at: d.minute, what: 'challenge.group (1)' }); }
      } else if (d.action === 'merge') { group.n++; group.ref.what = `challenge.group (${group.n})`; }
      else pushes.push({ at: null, what: `challenge ${d.action} (friend at ${t})` });
    }
    pushes.sort((a, b) => (a.at ?? 9999) - (b.at ?? 9999));
    const sent = pushes.filter((x) => x.at != null);
    const unasked = sent.filter((x) => x.unasked).length;
    for (const x of sent) {
      if (!isAllowed(A, x.at)) problems.push(`${day} ${p.name}: ${x.what} at ${fmt(x.at)} is in quiet time (${quiet(day, x.at)})`);
    }
    if (unasked > 2) problems.push(`${day} ${p.name}: ${unasked} unasked`);
    const nb = rows.filter((r) => r.kind === 'nb').map((r) => r.minute);
    if (nb.length && (nb[1] !== nbStart(day) || nb[0] !== nbStart(day) - 10)) problems.push(`${day} ${p.name}: NB not exact`);
    const st = rows.find((r) => r.kind === 'study');
    if (st && nb.some((m) => Math.abs(m - st.minute) < 20)) problems.push(`${day} ${p.name}: study within 20 min of NB`);
    if (sent.length > 2 + p.extras) problems.push(`${day} ${p.name}: ${sent.length} > 2 + ${p.extras}`);
    worst[p.name] = Math.max(worst[p.name] || 0, sent.length);
    const skips = plan.skips.filter((s) => s.u === p.s.u).map((s) => `${s.kind}:${s.reason}`);
    out(`  - ${p.name}: ${sent.length} push(es), ${unasked} unasked`);
    for (const x of pushes) out(`      ${x.at == null ? '  -  ' : fmt(x.at)}  ${x.what}${x.unasked ? '  [U]' : ''}`);
    if (skips.length) out(`      skipped: ${skips.join(', ')}`);
  }
  out('');
}
out('=== WORST CASE PER STUDENT PER DAY (this week)');
for (const p of PROFILES) out(`  ${String(worst[p.name]).padStart(2)}  ${p.name}  (allowed: 2 + ${p.extras} chosen = ${2 + p.extras})`);
out(`  Overall worst: ${Math.max(...Object.values(worst))} (NB subscriber whose 4 friends finished: 2 unasked + 2 NB + 3 single + 1 group)`);
out('');
out(problems.length ? `PROBLEMS (${problems.length}):\n${problems.map((x) => `  ! ${x}`).join('\n')}` : 'CHECKS: all passed (unasked <= 2, nothing in quiet time, NB exact, study 20+ min from NB, total <= 2 + chosen).');
const text = `${lines.join('\n')}\n`;
process.stdout.write(text);
writeFileSync(join(ROOT, 'docs', 'claude', 'NOTIF_DAY_SIM.txt'), text.replace(/\n/g, '\r\n'));
process.exitCode = problems.length ? 1 : 0;
