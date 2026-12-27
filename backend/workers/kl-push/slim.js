// The database autopilot seen from outside (founder + advisor 26 Dec 2026). The work itself runs on GitHub (.github/workflows/slim_autopilot.yml);
// kl-push is the second pair of eyes, because its clock (Cloudflare) does not depend on GitHub:
//   1) 08:00 report: one line about the autopilot + "400 MB in about N weeks" (SQL 246 slim_state, slim_daily). SQL not run = no line.
//   2) dead-man alarm: no good autopilot run for 36 hours = one Telegram message a day.
//   3) keepalive, once a night: GitHub switches timed jobs off after 60 days without activity in a public repository. A job that GitHub
//      switched off is switched on again; a job a PERSON switched off stays off. A backup or autopilot that did not start tonight is started.
//   4) says when the GitHub key is about to end (if GitHub tells the date).
import { REPO, algiers, alertOnce, dispatch } from './autopilot.js';

const TIMEOUT = 15_000;
const WATCH_HOURS = 36;
export const WARN_DAYS = [21, 14, 7, 3, 2, 1, 0];

// ------------------------------------------------------------------ 1) + 2) report and dead-man alarm
/** Per skill, from the last night's own judgement (tools/slim/core.py safe_line): may the founder switch it on? yes = with the one line of SQL. */
export function safeLines(s) {
  if (s?.last_run?.status !== 'ok') return [];
  return Object.entries(s.last_run.summary?.skills || {}).filter(([n, k]) => /^slim_[a-z0-9_]+$/.test(n) && k?.safe && !s.skills?.[n]?.on).map(([n, k]) => {
    const yes = k.safe.yes === true && !s.skills?.[n]?.halted;
    return `SAFE TO SWITCH ON ${n}: ${yes ? 'yes' : 'no'} (${String(k.safe.why || '').slice(0, 160)})`
      + (yes ? `. SQL: update public.app_config set value = 'true'::jsonb where key in ('slim_autopilot', '${n}');` : '');
  });
}
export function slimLines(s, d) {
  const out = [];
  if (d?.db_mb > 0) {
    const w = d.weeks_to_400;
    const f = w === 0 ? 'already above 400 MB' : w >= 999 ? '400 MB is years away' : w != null ? `400 MB in about ${w} weeks (${d.mb_per_week > 0 ? '+' : ''}${d.mb_per_week} MB a week)`
      : d.mb_per_week != null ? 'the database is not growing' : `forecast after 14 days (now ${d.days})`;
    out.push(`Size forecast: ${f}`);
    if (d.bloat?.length) out.push(`Free space inside tables: ${d.bloat.map((x) => `${x.t} ${x.mb} MB`).join(', ')}`);
  }
  if (s?.last_run) {
    const names = Object.entries(s.skills || {});
    const halted = names.filter(([, k]) => k.halted).map(([n]) => n);
    const on = names.filter(([n, k]) => k.on && n !== 'slim_brain').length;
    const done = Object.values(s.last_run.summary?.skills || {}).reduce((a, k) => a + (k.units || 0), 0);
    const would = Object.values(s.last_run.summary?.skills || {}).reduce((a, k) => a + (k.would || 0), 0);
    const mode = !s.master ? 'report only' : on ? `on (${on} skills)` : 'on, but every skill is off';
    out.push(`Autopilot: ${mode}, last run ${s.last_run.status === 'ok' ? 'OK' : s.last_run.status}, ${s.last_run.mode === 'live' ? `${done} units done` : `${would} units would go`}`
      + (halted.length ? `. STOPPED until you clear it: ${halted.join(', ')}` : ''));
    out.push(...safeLines(s));
  }
  return out;
}

/** Only after the first run ever: before the go-live there is nothing to miss. */
export function slimAlert(s, nowMs) {
  if (!s?.last_run) return null;
  const last = s.last_good ? Date.parse(s.last_good) : Date.parse(s.last_run.started_at);
  const h = (nowMs - last) / 3600_000;
  return h > WATCH_HOURS ? `The database autopilot has had no good run for ${Math.round(h)} hours. Students are not affected; the database only grows a little. See the runbook, "No good run for 36 hours".` : null;
}

export async function slimReport(env, rpc, nowMs) {
  const quiet = (fn) => Promise.resolve().then(() => rpc(env, fn, {})).catch(() => null); // SQL 246 not run = nothing
  const [s, d] = [await quiet('slim_state'), await quiet('slim_daily')];
  const a = slimAlert(s, nowMs);
  return { lines: slimLines(s, d), alerts: a ? [{ key: 'slim_dead', text: a }] : [] };
}

// ------------------------------------------------------------------ 3) keepalive
// at (Algiers minutes): the check comes after the time the job should have run by GitHub's own clock.
export const NIGHT_JOBS = [
  { workflow: 'db_backup.yml', title: 'Database backup (backup)', inputs: { mode: 'backup' } },
  { workflow: 'slim_autopilot.yml', title: 'Database autopilot (night)', inputs: { mode: 'night' } },
];
export const KEEP_AT = { 'db_backup.yml': 4 * 60 + 15, 'slim_autopilot.yml': 6 * 60 + 15 };

async function gh(env, path, fetchImpl, method = 'GET') {
  return fetchImpl(`https://api.github.com/repos/${REPO}/actions/${path}`, {
    method,
    headers: { authorization: `Bearer ${String(env.GH_DISPATCH_TOKEN).trim()}`, accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28', 'user-agent': 'kl-push' },
    signal: AbortSignal.timeout(TIMEOUT),
  });
}

/** Days until the GitHub key ends, from the header GitHub sends with every answer; null = no date (or an unknown form). */
export function keyDays(header, nowMs) {
  const m = /^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})/.exec(String(header || ''));
  if (!m) return null;
  return Math.floor((Date.parse(`${m[1]}T${m[2]}Z`) - nowMs) / 86400_000);
}

/** The night job starts only if it ran well before (so it is live) and has no run since midnight UTC that is good or still going. */
export function mustStart(runs, title, nowMs) {
  const mine = (runs || []).filter((r) => r.display_title === title);
  if (!mine.some((r) => r.conclusion === 'success')) return false;
  const day = new Date(nowMs).toISOString().slice(0, 10);
  const today = mine.filter((r) => String(r.created_at).slice(0, 10) === day);
  return !today.some((r) => r.status !== 'completed' || r.conclusion === 'success') && today.length < 3;
}

export async function keepalive(env, rpc, now, fetchImpl = (...a) => fetch(...a)) {
  const { minute } = algiers(now);
  const jobs = NIGHT_JOBS.filter((j) => minute >= KEEP_AT[j.workflow] && minute < KEEP_AT[j.workflow] + 15);
  if (!jobs.length) return null;
  if (!String(env?.GH_DISPATCH_TOKEN || '').trim()) return { why: 'no token' };
  const log = { enabled: [], started: [], failed: [] };
  const res = await gh(env, 'workflows?per_page=100', fetchImpl);
  if (!res.ok) return { why: `github ${res.status}` }; // a dead key: dispatchProblem (autopilot.js) already tells the founder
  const ends = res.headers.get('github-authentication-token-expiration');
  const days = keyDays(ends, now.getTime());
  log.key_ends = ends ? String(ends).slice(0, 10) : 'no date from GitHub'; // only a date, for the log
  if (jobs[0].workflow === 'db_backup.yml' && days !== null && (days <= 7 || WARN_DAYS.includes(days))) {
    await alertOnce(env, rpc, 'key_github_ends', `The GitHub key GH_DISPATCH_TOKEN ends in ${days} days (${log.key_ends}). After that kl-push cannot start the GitHub jobs any more. Renew it now: runbook, "Keys".`);
  }
  const all = (await res.json()).workflows || [];
  for (const w of all.filter((x) => x.state === 'disabled_inactivity').slice(0, 15)) {
    const file = w.path.split('/').pop();
    const r = await gh(env, `workflows/${w.id}/enable`, fetchImpl, 'PUT');
    log[r.status === 204 ? 'enabled' : 'failed'].push(file);
  }
  if (log.failed.length) {
    await alertOnce(env, rpc, 'jobs_switched_off', `GitHub switched jobs off because the project was quiet for 60 days, and kl-push could not switch them on again: ${log.failed.join(', ')}. Do it by hand: runbook, "GitHub switched a job off".`);
  }
  for (const j of jobs) {
    const w = all.find((x) => x.path.endsWith(`/${j.workflow}`));
    if (!w || w.state === 'disabled_manually') continue; // not there yet, or a person switched it off
    const r = await gh(env, `workflows/${j.workflow}/runs?per_page=30`, fetchImpl);
    if (r.ok && mustStart((await r.json()).workflow_runs, j.title, now.getTime())) log.started.push(await dispatch(env, j));
  }
  return log;
}
