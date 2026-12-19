// AUTOPILOT part 1 (founder 4 Dec) inside kl-push - the 15-min Cloudflare cron is the reliable clock.
//   1) dispatch: starts the GitHub jobs that are due (GitHub's own cron skips runs). Jobs are idempotent, so a
//      double start is harmless. Generalises telegram_kick.js.
//   2) watch: once an hour (06:00-22:59 Algiers) checks that today's things happened; problems -> founder alert.
//   3) circuit breaker: a push kind above its cap in one run is NOT sent, is paused (app_config push_paused_kinds)
//      and the founder is told. The other kinds keep running.
//   4) Sunday 09:00 summary.
// Alerts = private Telegram message from the Fhemt bot to the founder only, at most once a day per problem
// (SQL 113 autopilot_alert_once). Never throws: the push job must never fail because of the autopilot.
// Health check 19 Dec (advisor OK): a failed Telegram send gives the "sent today" mark back (SQL 181
// autopilot_alert_release) so the next run tries again; a failed job start (github 4xx = token dead / workflow
// missing) is an alert; once an hour a heartbeat file goes to the CDN (the daily GitHub check watches it).
// Secrets (optional; without them that part does nothing): GH_DISPATCH_TOKEN, TELEGRAM_BOT_TOKEN, FOUNDER_CHAT_ID.

export const REPO = 'Broeshasha/kampuslinkapp';
export const CDN = 'https://files.kampus-link.com';
export const STATE_URL = `https://raw.githubusercontent.com/${REPO}/telegram-state/sent.json`;
const TIMEOUT = 5000;

// Algeria = UTC+1 all year, no summer time. The server decides "today".
export function algiers(now = new Date()) {
  const t = new Date(now.getTime() + 3600_000);
  return {
    day: t.toISOString().slice(0, 10),
    dow: t.getUTCDay(), // 0 = Sunday ... 5 = Friday, 6 = Saturday
    minute: t.getUTCHours() * 60 + t.getUTCMinutes(),
  };
}
export const addDays = (day, n) => new Date(Date.parse(`${day}T00:00:00Z`) + n * 86400_000).toISOString().slice(0, 10);
const hm = (h, m = 0) => h * 60 + m;
const firstTickOfHour = (minute) => minute % 60 < 15;

// ------------------------------------------------------------------ 1) dispatch
// status = readStatus(): {prepare: {horizon}, check: check.json or null, streams}.
export function dueDispatches(now, status) {
  const { day, dow, minute } = algiers(now);
  const out = [];
  if (minute >= hm(6) && minute < hm(22)) {
    out.push({ workflow: 'telegram_daily.yml', inputs: { mode: 'auto' }, why: 'telegram slot' });
  }
  // prepare (Daily 5 + channels + Night Battle ... 60 days): Sunday 04:00, or any hour when the horizon is short
  const horizon = status?.prepare?.horizon || null;
  const short = !horizon || horizon < addDays(day, 50);
  const sundayRun = dow === 0 && minute >= hm(4) && minute < hm(4, 15);
  if (sundayRun || (short && firstTickOfHour(minute) && minute >= hm(3) && minute < hm(22))) {
    out.push({ workflow: 'daily5.yml', inputs: { dry_run: 'false' }, why: sundayRun ? 'weekly prepare' : 'horizon short' });
  }
  // early check (day after tomorrow + tomorrow): 09:00, retried every hour until 12:59 and at 15:00
  const checked = status?.check?.day === day && status?.check?.ok === true;
  const inWindow = (minute >= hm(9) && minute < hm(13)) || (minute >= hm(15) && minute < hm(16));
  if (!checked && inWindow && firstTickOfHour(minute)) {
    out.push({ workflow: 'autopilot_check.yml', inputs: {}, why: 'daily check' });
  }
  // Night Battle games (build 60 days, arm the next 36 h when the switch is on): 05:00, second chance 13:00
  if ((minute >= hm(5) && minute < hm(5, 15)) || (minute >= hm(13) && minute < hm(13, 15))) {
    out.push({ workflow: 'night_battle.yml', inputs: {}, why: 'night battle games' });
  }
  return out;
}

export async function dispatch(env, job) {
  const token = String(env?.GH_DISPATCH_TOKEN || '').trim();
  if (!token) return { workflow: job.workflow, started: false, why: 'no token' };
  try {
    const res = await fetch(`https://api.github.com/repos/${REPO}/actions/workflows/${job.workflow}/dispatches`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`, accept: 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28', 'user-agent': 'kl-push', 'content-type': 'application/json',
      },
      body: JSON.stringify({ ref: 'main', inputs: job.inputs || {} }),
      signal: AbortSignal.timeout(TIMEOUT),
    });
    if (res.status === 204 || res.status === 200) return { workflow: job.workflow, started: true };
    return { workflow: job.workflow, started: false, why: `github ${res.status}` };
  } catch (e) {
    return { workflow: job.workflow, started: false, why: e?.name === 'TimeoutError' ? 'timeout' : 'network' };
  }
}

// ------------------------------------------------------------------ 2) watch
// facts: { status, daily5: {se: 200, m: 404}, telegram: {poll, card, solution} (sent today?), watch (SQL),
//          home: http status of kl-home without login (401 = alive) or null when not checked }
// Returns problems [{key, text}] in plain English (what broke, did it fix itself, must the founder act).
export function findProblems(now, facts) {
  const { day, minute } = algiers(now);
  const p = [];
  const status = facts.status;
  if (!status) {
    p.push({ key: 'status_missing', text: 'The CDN could not be read to check the coming days. I will keep trying; nothing to do unless this repeats in 2 hours.' });
  } else {
    const horizon = status.prepare?.horizon;
    if (!horizon || horizon < addDays(day, 30)) {
      p.push({ key: 'horizon_short', text: `Content is prepared only until ${horizon || 'unknown'} (should be 60 days ahead). The preparation job is restarted every hour. Nothing to do unless this is still here tomorrow.` });
    }
    if (minute >= hm(13) && !(status.check?.day === day && status.check?.ok)) {
      const why = (status.check?.problems || []).slice(0, 3).join('; ');
      p.push({ key: 'check_failed', text: `The 09:00 check of the coming days did not pass${why ? `: ${why}` : ' (it did not run)'}. It is retried automatically; backup content is used tomorrow if still broken. Nothing to do now.` });
    }
  }
  for (const [stream, code] of Object.entries(facts.daily5 || {})) {
    if (code !== 200) p.push({ key: `daily5_${stream}`, text: `Today's Daily 5 file for stream ${stream} is not on the CDN (HTTP ${code}). Students of this stream see "not available". The check job will put backup questions; tell Claude if this is still here in 2 hours.` });
  }
  const tg = facts.telegram;
  if (tg) {
    if (minute >= hm(14) && !tg.poll) {
      p.push({ key: 'tg_poll', text: minute < hm(18)
        ? 'Telegram: today\'s 13:00 poll was not posted yet. It is retried every 15 min until 17:59. Nothing to do.'
        : 'Telegram: today\'s 13:00 poll was not posted (its window ended at 18:00; it is never posted late). Tonight\'s solution is skipped; tomorrow runs normally. Nothing to do.' });
    }
    if (minute >= hm(21) && !tg.card) p.push({ key: 'tg_card', text: 'Telegram: today\'s 20:00 card was not posted. It is retried until 21:29. Nothing to do.' });
    if (minute >= hm(22) && tg.poll && !tg.solution) p.push({ key: 'tg_solution', text: 'Telegram: the 21:30 solution was not posted. Students who answered the poll did not get the answer. Tell Claude tomorrow.' });
  }
  const w = facts.watch;
  // SQL 121: on a Ramadan day the reminder pushes come after 22:00 (after tarawih), after the last hourly check:
  // no "no push today" alert then.
  if (w && minute >= hm(21) && !w.ramadan_today) {
    const avg = Number(w.pushes_7d_avg || 0);
    if (avg >= 5 && Number(w.pushes_today || 0) === 0 && w.config?.push_daily5_enabled !== false) {
      p.push({ key: 'pushes_zero', text: `No reminder push was sent today (usual: about ${avg} a day). Pushes may be broken. Tell Claude.` });
    }
  }
  if (facts.home != null && facts.home !== 401 && facts.home !== 200) {
    p.push({ key: 'home_down', text: `The Home service (kl-home) answers HTTP ${facts.home}. The app shows the last saved Home. Tell Claude if this is still here in an hour.` });
  }
  return p;
}

export function telegramSentToday(state, day) {
  const d = state?.days?.[day] || {};
  return { poll: !!d.poll, card: !!(d.card || d.session), solution: !!d.solution };
}

// Status = check.json (written by autopilot_check.yml) + the Daily 5 horizon (the last day every stream has a file,
// from the per-stream index the prepare job uploads last). Missing files -> null parts (= problems / dispatch).
export function horizonOf(indexes) {
  const ends = indexes.map((ix) => (ix && ix.days ? Object.keys(ix.days).sort().pop() : null));
  if (!ends.length || ends.some((e) => !e)) return null;
  return ends.sort()[0];
}

export async function readStatus(day) {
  const bust = `?d=${day}-${Date.now() % 100000}`;
  const check = await getJson(`${CDN}/v1/autopilot/check.json${bust}`).catch(() => null);
  const streams = Array.isArray(check?.streams) && check.streams.length ? check.streams : ['se', 'm'];
  const indexes = [];
  for (const s of streams) indexes.push(await getJson(`${CDN}/v1/daily5/${s}/index.json${bust}`).catch(() => null));
  return { prepare: { horizon: horizonOf(indexes) }, check, streams };
}

async function getJson(url) {
  const res = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT), cf: { cacheTtl: 0 } });
  if (!res.ok) return null;
  return res.json();
}

async function headCode(url) {
  try {
    const res = await fetch(url, { method: 'HEAD', signal: AbortSignal.timeout(TIMEOUT) });
    return res.status;
  } catch { return 0; }
}

export async function gatherFacts(env, now, rpc) {
  const { day } = algiers(now);
  const status = await readStatus(day).catch(() => null);
  const streams = status?.streams?.length ? status.streams : ['se', 'm'];
  const daily5 = {};
  for (const s of streams) daily5[s] = await headCode(`${CDN}/v1/daily5/${s}/${day}.json`);
  const tgState = await getJson(STATE_URL).catch(() => null);
  const watch = await rpc(env, 'autopilot_watch_state', {}).catch(() => null);
  let home = null;
  if (env.HOME && env.HOME.fetch) {
    try { home = (await env.HOME.fetch('https://kl-home/v1/home?lang=ar')).status; } catch { home = 0; }
  }
  return { status, daily5, telegram: tgState ? telegramSentToday(tgState, day) : null, watch, home };
}

// ------------------------------------------------------------------ 3) circuit breaker
export function circuitBreak(batch, caps, paused) {
  const pausedSet = new Set(Array.isArray(paused) ? paused : []);
  const counts = {};
  for (const m of batch) { const k = String(m.kind || 'comeback'); counts[k] = (counts[k] || 0) + 1; }
  const capOf = (k) => Number((caps && (caps[k] ?? caps.default)) ?? 1000);
  const pauseNow = Object.keys(counts).filter((k) => !pausedSet.has(k) && counts[k] > capOf(k));
  for (const k of pauseNow) pausedSet.add(k);
  const send = batch.filter((m) => !pausedSet.has(String(m.kind || 'comeback')));
  return { send, pauseNow, counts, skipped: batch.length - send.length };
}

// ------------------------------------------------------------------ 4) alerts
/** true = delivered, false = Telegram refused / network, null = no secrets (nothing to retry). */
export async function sendFounder(env, text) {
  const token = String(env?.TELEGRAM_BOT_TOKEN || '').trim();
  const chat = String(env?.FOUNDER_CHAT_ID || '').trim();
  if (!token || !chat) return null;
  try {
    const res = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ chat_id: chat, text: `Fhemt autopilot\n${text}`, disable_web_page_preview: true }),
      signal: AbortSignal.timeout(TIMEOUT),
    });
    return res.ok;
  } catch { return false; } // never log the URL (it carries the bot token)
}

// once a day per key (SQL 113); without the SQL (not run yet) it sends nothing rather than every 15 min
export async function alertOnce(env, rpc, key, text, fixed = false) {
  let first = false;
  try { first = await rpc(env, 'autopilot_alert_once', { p_key: key, p_text: text, p_fixed: fixed }); } catch { return false; }
  if (first !== true) return false;
  const ok = await sendFounder(env, (fixed ? '✅ Fixed itself: ' : '⚠ ') + text);
  if (ok === false) await releaseAlert(env, rpc, key);
  return ok === true;
}

/** Telegram failed: give today's mark back so the next run sends it again (SQL 181; missing = as before). */
export async function releaseAlert(env, rpc, key) {
  try { await rpc(env, 'autopilot_alert_release', { p_key: key }); } catch { /* before SQL 181: no retry */ }
}

// ------------------------------------------------------------------ 6) job start failures + heartbeat
/** A job start that GitHub refused (4xx: token expired / no rights / workflow missing) -> one alert a day. */
export function dispatchProblem(results) {
  const bad = (results || []).filter((d) => d && d.started === false && /^github 4\d\d$/.test(String(d.why || '')));
  if (!bad.length) return null;
  const codes = [...new Set(bad.map((d) => d.why.slice(7)))].join(', ');
  const dead = bad.some((d) => d.why === 'github 401' || d.why === 'github 403');
  return {
    key: 'dispatch_failed',
    text: `kl-push could not start GitHub jobs (${bad.map((d) => d.workflow).join(', ')}; GitHub answered ${codes}). `
      + (dead
        ? 'The GitHub key GH_DISPATCH_TOKEN has probably expired. Jobs now only run on GitHub\'s own late timer. '
          + 'Renew it (runbook "Keys": GitHub > Settings > Developer settings > Fine-grained tokens > Regenerate, then '
          + '`wrangler secret put GH_DISPATCH_TOKEN --config wrangler.toml` in backend/workers/kl-push) and tell Claude.'
        : 'A job file may be missing on main. Tell Claude.'),
  };
}

export const HEARTBEAT_KEY = 'v1/autopilot/heartbeat.json';
/** Once an hour: a tiny public file with the time only (no data). Never throws. */
export async function writeHeartbeat(env, now) {
  if (!env?.FILES?.put) return false;
  try {
    await env.FILES.put(HEARTBEAT_KEY, JSON.stringify({ at: now.toISOString(), worker: 'kl-push' }),
      { httpMetadata: { contentType: 'application/json', cacheControl: 'public, max-age=60' } });
    return true;
  } catch { return false; }
}

export function summaryText(s) {
  const open = Array.isArray(s?.open_today) ? s.open_today : [];
  const head = Number(s?.problems_7d || 0) === 0 && open.length === 0
    ? 'All good ✅'
    : `⚠ Needs you: ${open.length ? open.slice(0, 3).join(' | ') : `${s.problems_7d} problem(s) this week, see earlier messages`}`;
  return `Weekly summary\n${head}\n· ${s?.students_3plus_days ?? '?'} students studied 3+ days this week (${s?.students_any_day ?? '?'} studied at least once)\n· ${s?.fixed_7d ?? 0} problems fixed automatically`;
}

// ------------------------------------------------------------------ 5) guest sign-up spike (SQL 133, captcha OFF)
// Every tick (day and night: bot waves often come at night). One alert per Algiers hour at most.
export function signupSpike(s) {
  if (!s || s.last_hour == null) return null;
  const cfg = s.cfg || {};
  const maxHour = Number(cfg.max_hour ?? 1000), ratio = Number(cfg.ratio ?? 5), minHour = Number(cfg.min_hour ?? 30);
  const last = Number(s.last_hour), avg = Number(s.avg_hour_7d || 0);
  const why = last > maxHour ? `more than ${maxHour}`
    : (last >= minHour && last > ratio * avg) ? `${ratio}x the usual ${avg} an hour` : null;
  if (!why) return null;
  return `Guest sign-ups spike: ${last} new guest accounts in the last hour (${why}). Captcha is OFF, so this may be bots. `
    + 'Check Supabase > Authentication; if it looks like abuse, turn captcha back on (app_config guest_captcha = true + Supabase Bot protection) and tell Claude.';
}

// ------------------------------------------------------------------ the cron tick
export async function autopilotTick(env, rpc, now = new Date()) {
  const log = { dispatched: [], problems: [] };
  try {
    const { day, dow, minute } = algiers(now);
    const status = await readStatus(day).catch(() => null);
    for (const job of dueDispatches(now, status)) log.dispatched.push(await dispatch(env, job));
    const dp = dispatchProblem(log.dispatched);
    if (dp) { log.problems.push(dp); await alertOnce(env, rpc, dp.key, dp.text); }
    if (firstTickOfHour(minute)) log.heartbeat = await writeHeartbeat(env, now);
    if (minute >= hm(6) && minute < hm(23) && firstTickOfHour(minute)) {
      const facts = await gatherFacts(env, now, rpc);
      log.problems.push(...findProblems(now, facts));
      for (const p of log.problems) await alertOnce(env, rpc, p.key, p.text);
    }
    const su = await rpc(env, 'autopilot_signup_state', {}).catch(() => null);
    const spike = signupSpike(su);
    if (spike) {
      log.problems.push({ key: 'signup_spike', text: spike });
      await alertOnce(env, rpc, `signup_spike:${day}T${String(Math.floor(minute / 60)).padStart(2, '0')}`, spike);
    }
    if (dow === 0 && minute >= hm(9) && minute < hm(9, 15)) {
      const s = await rpc(env, 'autopilot_weekly_summary', {}).catch(() => null);
      if (s) await alertOnce(env, rpc, 'summary:week', summaryText(s));
    }
  } catch (e) {
    log.error = String(e).slice(0, 200);
  }
  return log;
}
