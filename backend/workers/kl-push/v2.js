// Notifications V2 - the cron part of kl-push (NOTIF_V2_DESIGN.md sections 1, 6-9; NOTIF_V2_DECISIONS.md).
// mode (app_config notif_v2.mode, read EVERY run):
//   off    = today's behaviour (worker.js legacy path) + ONLY the founder's test buttons (notif_test_me rows, SQL 155:
//            "any mode"); no plan, no mirror, no summary
//   shadow = plan + log (kl_notif_sends), send NOTHING except founder test rows; the old push_batch still sends
//   on     = v2 sends (through the Outbox Durable Object); push_batch is not called
// Supabase stays light: a few batched RPCs per run. All sending, waiting, retrying and text filling on Cloudflare.
import { planDay, algiersOf, addDays, PLANNER_ID } from './planner.js';
import { pickTexts, LANGS, CATALOG } from './variants.js';
import { fcmV3Message, fcmLegacyMessage, realKindForm, studyTtl } from './fcm.js';
import { alertText, summaryText, modeLine, dailyProblems, isPaused } from './protect.js';
import { alertOnce, sendFounder, releaseAlert } from './autopilot.js';
import { sbSelect } from './sb.js';
import { reportArgs } from './outbox.js';
import { sbSecret } from './sb_key.js';
import { costStep, costOf, costLine, costAlert, planGbOf } from './cost.js';
import { healthReport } from './health.js';
import { socialStep, buddyNight, hiddenAlerts } from './social.js';
import { planDay as brainPlanDay, plannerMode, hintMap, planDiff, addDiff, brainSummaryLine, brainNightLine } from './brain_planner.js';

export const MODES = ['off', 'shadow', 'on'];
export const OUTBOX_NAME = 'outbox-v1';
export const ACTIVE_KEY = 'v1/notif/active.json';

// ------------------------------------------------------------------ config

/** app_config notif_v2 + notif_v2_held (SQL 153). Missing key = off. Unknown mode = off + alert.
 * paused = the held kinds object {"study": {"at", "why"}} (notif_hold_kind / notif_release_kind). */
export function parseConfig(rows) {
  const by = Object.fromEntries((Array.isArray(rows) ? rows : []).map((r) => [r.key, r.value]));
  const cfg = by.notif_v2 && typeof by.notif_v2 === 'object' ? by.notif_v2 : {};
  const raw = cfg.mode ?? 'off';
  const mode = MODES.includes(raw) ? raw : 'off';
  const held = by.notif_v2_held && typeof by.notif_v2_held === 'object' ? by.notif_v2_held : {};
  return { mode, bad: MODES.includes(raw) ? null : String(raw).slice(0, 20), cfg, paused: held };
}

export async function readConfig(env, fetchImpl) {
  return parseConfig(await sbSelect(env, 'app_config', 'select=key,value&key=in.(notif_v2,notif_v2_held)', fetchImpl));
}

// ------------------------------------------------------------------ Outbox (one Durable Object)

export function outbox(env) {
  if (!env.OUTBOX) return null;
  const stub = env.OUTBOX.get(env.OUTBOX.idFromName(OUTBOX_NAME));
  const call = async (body) => (await stub.fetch('https://outbox/', { method: 'POST', body: JSON.stringify(body) })).json();
  return {
    enqueue: (sends, opts) => call({ op: 'enqueue', sends, opts }),
    get: async (key) => (await call({ op: 'meta_get', key })).value,
    set: (key, value) => call({ op: 'meta_set', key, value }),
  };
}

// ------------------------------------------------------------------ R2 inputs (cached in memory)

let feedCache = { at: 0, feeds: {} };
/** {channel id: ISO of its newest post at or before now} from the CDN feeds (R2 FILES). */
export async function channelLatest(env, nowMs) {
  if (!env.FILES) return {};
  if (nowMs - feedCache.at > 3600_000) {
    const feeds = {};
    try {
      const ix = await env.FILES.get('v1/channels/index.json');
      const index = ix ? JSON.parse(await ix.text()) : { channels: [] };
      for (const c of (index.channels || []).slice(0, 40)) {
        if (!/^[a-z0-9-]{2,40}$/.test(String(c.id))) continue;
        const f = await env.FILES.get(`v1/channels/${c.id}/feed.json`);
        if (!f) continue;
        const feed = JSON.parse(await f.text());
        feeds[c.id] = (feed.posts || []).map((p) => Date.parse(p.at)).filter(Number.isFinite).sort((a, b) => a - b);
      }
      feedCache = { at: nowMs, feeds };
    } catch (e) { console.error('kl-push v2 feeds', String(e).slice(0, 80)); }
  }
  return latestFrom(feedCache.feeds, nowMs);
}
export function latestFrom(feeds, nowMs) {
  const out = {};
  for (const [id, times] of Object.entries(feeds)) {
    let best = null;
    for (const t of times) if (t <= nowMs) best = t;
    if (best != null) out[id] = new Date(best).toISOString();
  }
  return out;
}
export const _resetFeeds = () => { feedCache = { at: 0, feeds: {} }; };

/** Today's Night Battle games from the private schedule (kl-live's live/schedule.json, read only). */
export async function nbGames(env, day) {
  if (!env.LIVE_PRIVATE) return [];
  try {
    const o = await env.LIVE_PRIVATE.get('live/schedule.json');
    const sched = o ? JSON.parse(await o.text()) : { games: [] };
    return (sched.games || []).filter((g) => g && g.starts_at && algiersOf(g.starts_at).day === day)
      .map((g) => ({ id: g.id, starts_at: g.starts_at, streams: g.streams || null, shared: !!g.shared }));
  } catch { return []; }
}

// ------------------------------------------------------------------ broadcast mirror (kl-home reads it)

/** notif_broadcasts_active() rows -> the public mirror: no counts, no user data. */
export function activeJson(rows, nowMs) {
  const list = [];
  for (const b of Array.isArray(rows) ? rows : []) {
    if (!b || b.card === false || b.status === 'cancelled') continue; // SQL 153 already filters; kept as a second lock
    const start = Date.parse(b.starts_at);
    const end = Date.parse(b.ends_at);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= nowMs || start > nowMs + 10 * 60_000) continue;
    const text = (o) => Object.fromEntries(LANGS.filter((l) => typeof o?.[l] === 'string' && !o[l].includes('{name}')).map((l) => [l, o[l].slice(0, 140)]));
    const title = text(b.title);
    const body = text(b.body);
    if (!Object.keys(body).length) continue;
    const a = b.audience && typeof b.audience === 'object' ? b.audience : { all: true };
    list.push({ id: String(b.id).startsWith('bc_') ? String(b.id).slice(0, 40) : `bc_${b.id}`, title, body, ...(b.route ? { route: String(b.route) } : {}),
      starts_at: new Date(start).toISOString(), ends_at: new Date(end).toISOString(), dismissible: true,
      audience: { streams: Array.isArray(a.streams) ? a.streams : null, langs: Array.isArray(a.langs) ? a.langs : null } });
  }
  return { v: 1, broadcasts: list };
}

async function mirror(env, rpc, box, nowMs) {
  if (!env.FILES) return;
  const rows = await rpc(env, 'notif_broadcasts_active', { p_now: new Date(nowMs).toISOString() });
  const doc = activeJson(rows, nowMs);
  const text = JSON.stringify(doc);
  if (box && (await box.get('mirror')) === text) return;
  await env.FILES.put(ACTIVE_KEY, text, { httpMetadata: { contentType: 'application/json', cacheControl: 'public, max-age=60' } });
  if (box) await box.set('mirror', text);
}

// ------------------------------------------------------------------ due sends -> messages

/** Expiry of a send (ms): NB before = until the start, NB start = 300 s, test = 600 s, else 1 h after due. */
export function expiryOf(send, dueMs, cfg = {}) {
  const { kind, form, test } = realKindForm(send);
  if (test) return dueMs + (cfg.test_ttl_s || 600) * 1000;
  if (kind === 'nb' && form === 'nb_before') return dueMs + (cfg.nb_minutes_before || 10) * 60_000;
  if (kind === 'nb' && form === 'nb_start') return dueMs + (cfg.nb_start_ttl_s || 300) * 1000;
  if (kind === 'study') return dueMs + studyTtl(dueMs) * 1000; // until 23:00 Algiers
  if (Number.isInteger(send.ttl_s) && send.ttl_s > 0 && send.ttl_s <= 3600) return dueMs + send.ttl_s * 1000; // SQL 153
  return dueMs + (cfg.ttl_s || 3600) * 1000;
}

/**
 * One notif_due send -> the Outbox hand-over {sid, u, kind, ..., items: [{token, legacy, msg}]} or a result to report
 * right away ({sid, status: 'skipped', reason}). Tokens with notif_perm=false are never used (decision 15).
 */
export function buildSend(send, nowMs, cfg = {}, testPrefix = CATALOG.test_prefix) {
  const { kind, form, test } = realKindForm(send);
  const s = { ...send, kind, form, test };
  const tokens = (Array.isArray(send.tokens) ? send.tokens : []).filter((t) => t && typeof t.t === 'string' && t.perm !== false);
  const v3 = tokens.filter((t) => !t.legacy);
  const legacy = tokens.filter((t) => t.legacy);
  const langOf = (t) => (LANGS.includes(t.lang) ? t.lang : LANGS.includes(send.lang) ? send.lang : 'ar');
  const langs = [...new Set(tokens.map(langOf))];
  if (!tokens.length) return { result: { sid: send.sid, status: 'skipped', reason: 'no_token' } };
  const picked = pickTexts(s, langs.length ? langs : ['ar']);
  if (!picked) return { result: { sid: send.sid, status: 'skipped', reason: 'no_variant' } };
  const items = [];
  for (const t of v3) {
    const l = langOf(t);
    items.push({ token: t.t, legacy: false, msg: fcmV3Message(t.t, { ...s, test_prefix: testPrefix?.[l] }, picked.texts[l], picked.variant_id, nowMs) });
  }
  for (const t of legacy) {
    const msg = test ? null : fcmLegacyMessage(t.t, s, picked.texts[langOf(t)], nowMs);
    if (msg) items.push({ token: t.t, legacy: true, msg });
  }
  if (!items.length) return { result: { sid: send.sid, status: 'skipped', reason: 'legacy_kind', variant: picked.variant_id } };
  const dueMs = send.exact_at ? Date.parse(send.exact_at) : nowMs;
  return {
    send: {
      sid: send.sid, u: send.u, kind, form, day: send.day, test, variant: picked.variant_id,
      due_ms: dueMs, exp_ms: expiryOf(s, dueMs, cfg), nb_start: kind === 'nb' && form === 'nb_start' && !test,
      in_lobby: !!send.in_lobby, items,
    },
  };
}

// ------------------------------------------------------------------ the run

async function countError(box, day, what) {
  if (!box) return;
  try {
    const cur = (await box.get(`errors:${day}`)) || { n: 0, what: [] };
    cur.n++;
    if (cur.what.length < 3) cur.what.push(what);
    await box.set(`errors:${day}`, cur);
  } catch { /* never fails the run */ }
}

/** The plan step: notif_day_windows + notif_plan_inputs -> planner -> notif_plan_commit. */
export const PLAN_PAGES_PER_RUN = 6; // 500 students a page (SQL plan_page): 3,000 per run, the rest next runs
export const HINT_PAGE = 1000;

/** brain_settings notif_planner through brain_worker_config() (SQL 169, service role). Error / missing = rules_v1. */
export async function readPlannerMode(env, rpc) {
  try { return plannerMode(await rpc(env, 'brain_worker_config', {})); } catch { return 'rules_v1'; }
}

/**
 * Brain hints for the students of the plan pages (SQL 169 brain_notif_hints_page, brain-on students only), read in
 * user-id order alongside the notif_plan_inputs pages: before a page is planned, hints are read up to its last
 * student. A read error = no hints for the rest of the run (= rules_v1 exactly) + counted.
 */
export function hintReader(env, rpc, after = null) {
  const st = { cursor: after, done: false, error: false, hints: {} };
  return {
    state: st,
    async upTo(maxU) {
      while (!st.done && !st.error && (st.cursor == null || st.cursor < maxU)) {
        try {
          const r = await rpc(env, 'brain_notif_hints_page', { p_after: st.cursor, p_limit: HINT_PAGE });
          Object.assign(st.hints, hintMap(r?.rows));
          const next = typeof r?.next_after === 'string' ? r.next_after : null;
          if (!next || (st.cursor != null && next <= st.cursor)) st.done = true;
          st.cursor = next;
        } catch (e) {
          console.error('kl-push brain hints', String(e).slice(0, 120));
          st.error = true;
          st.hints = {};
        }
      }
      return st.error ? {} : st.hints;
    },
  };
}

export async function planStep(env, rpc, box, conf, day, sinceIso, after = null, brainMode = 'rules_v1') {
  let windows = null;
  const planned = {};
  let rows = 0;
  let skips = 0;
  let cursor = after;
  const reader = brainMode === 'rules_v1' ? null : hintReader(env, rpc, after);
  let diff = null;
  let hinted = 0;
  for (let page = 0; page < PLAN_PAGES_PER_RUN; page++) {
    const inputs = await rpc(env, 'notif_plan_inputs', { p_day: day, p_since: sinceIso, p_after: cursor });
    windows = windows || inputs?.windows || (await rpc(env, 'notif_day_windows', { p_day: day }));
    const students = Array.isArray(inputs) ? inputs : inputs?.students || [];
    const input = {
      day, day_type: windows?.day_type, ramadan: !!windows?.ramadan, windows: windows || {},
      nb_games: await nbGames(env, day), cfg: { ...conf.cfg, ...(inputs?.cfg || {}) }, students,
    };
    let out = planDay(input);
    if (reader && students.length) {
      const maxU = students.reduce((m, x) => (x && typeof x.u === 'string' && x.u > m ? x.u : m), '');
      const hints = await reader.upTo(maxU);
      if (Object.keys(hints).length) {
        const b = brainPlanDay(input, hints);
        const d = planDiff(out, b, hints);
        hinted += d.hinted;
        diff = addDiff(diff, d);
        // shadow: rules_v1 is committed (and sends); brain_v1 only when the switch says so and the hints were read
        if (brainMode === 'brain_v1' && !reader.state.error) out = b;
      }
    }
    if (out.rows.length || out.skips.length) {
      await rpc(env, 'notif_plan_commit', { p_day: day, p_planner: out.planner || PLANNER_ID, p_rows: { rows: out.rows, skips: out.skips } });
    }
    if (out.alerts.includes('nb_quiet')) await alertOnce(env, rpc, `notif_nb_quiet:${day}`, alertText('nb_quiet'));
    for (const r of out.rows) planned[r.kind] = (planned[r.kind] || 0) + 1;
    rows += out.rows.length;
    skips += out.skips.length;
    cursor = inputs?.next_after || null;
    if (!cursor) break;
  }
  if (reader) {
    const st = (box && (await box.get(`brain_plan:${day}`))) || {};
    const next = { mode: brainMode, diff: addDiff(st.diff, diff || {}), errors: (st.errors || 0) + (reader.state.error ? 1 : 0) };
    if (box) await box.set(`brain_plan:${day}`, next);
    console.log('kl-push brain plan', JSON.stringify({ mode: brainMode, hinted, diff: diff || {}, error: reader.state.error }));
    return { planned, rows, skips, next_after: cursor, brain: { mode: brainMode, hinted, diff: diff || {}, error: reader.state.error } };
  }
  return { planned, rows, skips, next_after: cursor };
}

/** SQL 233 stream_open_due: rows are already 'queued' there; same builder, Outbox and log as an announcement. */
export async function streamOpenStep(env, rpc, box, conf, nowMs) {
  if (!box) throw new Error('no OUTBOX binding'); // before the RPC: it marks the students as told
  const list = (await rpc(env, 'stream_open_due', { p_now: new Date(nowMs).toISOString() }))?.sends || [];
  if (!list.length) return { due: 0 };
  const built = list.map((s) => buildSend(s, nowMs, conf.cfg));
  const results = built.filter((b) => b.result).map((b) => b.result);
  const hand = built.filter((b) => b.send).map((b) => b.send);
  if (results.length) await rpc(env, 'notif_report', reportArgs(results, []));
  if (hand.length) await box.enqueue(hand, { paused: conf.paused, budget: conf.cfg.budget || 2, planned: {} });
  return { due: list.length, handed: hand.length };
}

/**
 * One v2 run (cron every 5 min, mode shadow|on). deps: {rpc, fetch, nowMs}. Never throws: each step is separate,
 * an error is counted (daily check) and logged.
 */
export async function v2Tick(env, conf, deps) {
  const { rpc } = deps;
  const nowMs = deps.nowMs;
  const { day, minute } = algiersOf(nowMs);
  const box = outbox(env);
  const log = { mode: conf.mode };
  const step = async (name, fn) => {
    try { log[name] = await fn(); } catch (e) {
      if (/ 404 /.test(String(e))) { log[name] = 'sql not installed'; return; } // before SQL 153: quiet, not an error
      log[name] = `error ${String(e).slice(0, 120)}`;
      console.error('kl-push v2', name, String(e).slice(0, 200));
      await countError(box, day, name);
    }
  };
  if (conf.bad) await alertOnce(env, rpc, 'notif_config_bad', alertText('config_bad', { mode: conf.bad }));
  const off = conf.mode === 'off';

  // 00:10 Algiers: close yesterday (expire leftovers, back-off counters, studied_2h fallback, ladder steps)
  if (!off && minute >= 10 && minute < 15) {
    await step('close', () => rpc(env, 'notif_close_day', { p_day: addDays(day, -1) })); // idempotent per day
    // retention (decision 9, logs only): SQL 153 schedules it with pg_cron when installed; the Worker also calls it
    // once a day unless app_config notif_v2.retention_worker = false. Twice a day is harmless (INTERFACE 11).
    if (conf.cfg.retention_worker !== false) await step('retention', () => rpc(env, 'notif_retention', { p_keep_days: 90 }));
  }

  // plan: full at the first run from 06:30, then every hour at :30 only for what changed since the last plan
  await step('plan', async () => {
    if (off || minute < 390 || !box) return 'not yet';
    const last = await box.get(`plan:${day}`);
    const pending = await box.get(`plan_after:${day}`); // more pages of the same plan (big days): next runs
    if (!pending && last && !(minute % 60 >= 30 && minute % 60 < 35)) return 'done';
    if (!pending && last && Date.parse(last) > nowMs - 30 * 60_000) return 'recent';
    const since = pending ? ((await box.get(`plan_since:${day}`)) ?? null) : (last || null);
    const r = await planStep(env, rpc, box, conf, day, since, pending || null, await readPlannerMode(env, rpc));
    await box.set(`plan_after:${day}`, r.next_after || null);
    await box.set(`plan_since:${day}`, since);
    if (!r.next_after) await box.set(`plan:${day}`, new Date(nowMs).toISOString());
    const prev = (await box.get(`planned:${day}`)) || {};
    for (const [k, n] of Object.entries(r.planned)) prev[k] = (prev[k] || 0) + n;
    await box.set(`planned:${day}`, prev);
    return r;
  });

  if (!off) await step('mirror', () => mirror(env, rpc, box, nowMs));

  await step('due', async () => {
    const ctx = { channel_latest: off ? {} : await channelLatest(env, nowMs) };
    const due = await rpc(env, 'notif_due', { p_now: new Date(nowMs).toISOString(), p_ctx: ctx });
    const list = Array.isArray(due) ? due : due?.sends || []; // SQL 153: {mode, sends, counts}
    if (!list.length) return { due: 0 };
    const results = [];
    const hand = [];
    for (const send of list) {
      const b = buildSend(send, nowMs, conf.cfg);
      if (b.result) { results.push(b.result); continue; }
      const isTest = b.send.test;
      // SQL 153 hands out only founder tests in mode off and ends shadow rows itself ('skipped' 'shadow');
      // a non-test row that still comes back in off / shadow is never sent (second lock)
      if (off && !isTest) { results.push({ sid: send.sid, status: 'held', reason: 'mode_off', variant: b.send.variant }); continue; }
      if (conf.mode === 'shadow' && !isTest) { results.push({ sid: send.sid, status: 'held', reason: 'shadow', variant: b.send.variant }); continue; }
      if (!isTest && isPaused(conf.paused, b.send.kind)) { results.push({ sid: send.sid, status: 'held', reason: 'paused', variant: b.send.variant }); continue; }
      hand.push(b.send);
    }
    if (results.length) await rpc(env, 'notif_report', reportArgs(results, []));
    if (hand.length) {
      if (!box) throw new Error('no OUTBOX binding');
      const planned = (await box.get(`planned:${day}`)) || {};
      await box.enqueue(hand, { paused: conf.paused, budget: conf.cfg.budget || 2, planned });
    }
    return { due: list.length, handed: hand.length, reported: results.length };
  });

  // a bac stream opened: one push to the students who asked to be told (SQL 233; quiet while 233 is not installed)
  if (conf.mode === 'on' && !isPaused(conf.paused, 'broadcast')) await step('stream_open', () => streamOpenStep(env, rpc, box, conf, nowMs));
  // social alerts (SQL 202): opt-in, outside the budget; SQL answers nothing while the social switches are off
  if (conf.mode === 'on') await step('social', () => socialStep(env, rpc, box, conf, nowMs, reportArgs));
  // photos hidden after 3 reports (SQL 204): a private line to the founder, every 15 min, whatever the mode
  if (minute % 15 < 5) await step('social_alerts', () => hiddenAlerts(env, rpc, sendFounder));
  // second chance for the buddy night job (first run: 00:10 with the streak close); a closed day changes nothing
  if (!off && minute >= 30 && minute < 35) await step('buddy_night', () => buddyNight(env, rpc));

  // Supabase data out: one reading an hour (cost.js), whatever the mode
  if (box && minute % 60 < 5) await step('cost', () => costStep(env, box, day, (...a) => fetch(...a), sbSecret(env)));

  // 08:00 Algiers: the plain-English summary of yesterday + the daily checks (alerts only when wrong).
  // Every mode (health check 19 Dec, advisor OK): in off / shadow the summary says so and adds the old reminder
  // system's numbers. Window 08:00-08:59: a failed Telegram send is retried at the next run (SQL 181); the Outbox
  // remembers a finished day so the RPCs run once.
  if (minute >= 480 && minute < 540 && !(box && await box.get(`summary_done:${day}`).catch(() => null))) {
    await step('summary', async () => {
      const y = addDays(day, -1);
      const s = await rpc(env, 'notif_watch', { p_day: y });
      const prev = await rpc(env, 'notif_watch', { p_day: addDays(day, -2) }).catch(() => null);
      const legacy = conf.mode === 'on' ? null : await rpc(env, 'autopilot_watch_state', {}).catch(() => null);
      // stage 3b: one brain line when the brain planner ran yesterday (shadow / brain_v1); none = today's text exactly
      const brainLine = box ? brainSummaryLine(await box.get(`brain_plan:${y}`)) : null;
      // stage 4: one line about last night's brain job (SQL 171); missing function / no fresh run = no line
      const night = brainNightLine(await rpc(env, 'brain_nightly_summary', { p_last: 1 }).catch(() => null), [day, y]);
      const planGb = planGbOf(env);
      const cost = box ? costOf(await box.get('egress').catch(() => null), y, planGb) : null;
      const health = await healthReport(env, rpc, y, nowMs);
      const text = [summaryText(s), modeLine(conf.mode, legacy), brainLine, night, costLine(cost, planGb), ...health.lines].filter(Boolean).join('\n');
      const key = `notif_summary:${day}`;
      let result = 'already sent';
      if ((await rpc(env, 'autopilot_alert_once', { p_key: key, p_text: text, p_fixed: false }).catch(() => false)) === true) {
        const ok = await sendFounder(env, text);
        if (ok === false) {
          await releaseAlert(env, rpc, key);
          return 'telegram failed, retried next run'; // the daily checks below run on the retry
        }
        result = 'sent';
      }
      for (const p of dailyProblems(s, day, prev)) await alertOnce(env, rpc, p.key, p.text);
      if (costAlert(cost, planGb)) await alertOnce(env, rpc, 'supabase_egress_high', costAlert(cost, planGb));
      for (const p of health.alerts) await alertOnce(env, rpc, p.key, p.text);
      const errs = box ? await box.get(`errors:${y}`) : null;
      if (errs && errs.n >= 3) await alertOnce(env, rpc, 'notif_worker_errors', alertText('worker_errors', { n: errs.n, what: errs.what.join(', ') }));
      if (box) await box.set(`summary_done:${day}`, true);
      return result;
    });
  }
  return log;
}
