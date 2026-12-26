// KampusLink kl-push: server-side reminders (MOT-3) + founder test push (Phase 1 step 2) + nightly streak close
// (SQL 77). Cloudflare Worker, free plan.
// Every 15 min (Cron Trigger, wrangler.toml): asks Supabase push_batch() who needs a push, sends them through
// Firebase Cloud Messaging (HTTP v1), removes phones that are gone (push_dead_tokens).
// Test push (SQL 66, testers only):
//   POST /test        Authorization: Bearer <the student's Supabase access token>  (app button)
//   POST /admin-test  x-admin-token: <ADMIN_TOKEN>                                  (founder PC script)
//   Answer: {"ok":true,"sent":1,"failed":0,"errors":[]} - never a token.
// Settings (Worker > Settings > Variables and Secrets):
//   SB_URL       text    https://<project>.supabase.co
//   SUPABASE_SECRET_KEY secret  the Supabase SECRET key (sb_secret_...); old name SB_SECRET still read (sb_key.js)
//   FCM_SA       secret  the whole Firebase service-account JSON file
//   ADMIN_TOKEN  secret  long random text, only for the founder PC test script
// Visiting the Worker URL only says "kl-push ok" (no data, no secrets).
//   GH_DISPATCH_TOKEN secret  GitHub token (this repo, Actions read+write): starts the due GitHub jobs
//                             (autopilot.js; Telegram, prepare, daily check). Optional: without it nothing happens.
//   TELEGRAM_BOT_TOKEN + FOUNDER_CHAT_ID secrets: private autopilot alerts to the founder (optional).
// Service binding HOME (wrangler.toml) = kl-home, checked hourly by the autopilot.

import { autopilotTick, circuitBreak, alertOnce } from './autopilot.js';
import { sbSecret, serviceHeaders } from './sb_key.js';
import { readConfig, v2Tick, outbox } from './v2.js';
import { algiersOf } from './planner.js';
import { buddyNight } from './social.js';
import { keepalive } from './slim.js';

const enc = new TextEncoder();
const b64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const b64urlText = (s) => b64url(enc.encode(s));

let cached = { token: null, until: 0 };

async function googleToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  if (cached.token && cached.until > now + 60) return cached.token;
  const header = b64urlText(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64urlText(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(`${header}.${claims}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${header}.${claims}.${b64url(sig)}`,
  });
  if (!res.ok) throw new Error(`google token ${res.status} ${(await res.text()).slice(0, 200)}`);
  const j = await res.json();
  cached = { token: j.access_token, until: now + (j.expires_in || 3600) };
  return cached.token;
}

async function rpc(env, name, body) {
  const res = await fetch(`${env.SB_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: serviceHeaders(env, { 'content-type': 'application/json' }),
    body: JSON.stringify(body),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${name} ${res.status} ${text.slice(0, 200)}`);
  return text ? JSON.parse(text) : null; // void functions answer 204 with no body
}

// Only a phone that is really gone loses its token. A 400 about the MESSAGE (wrong field) must never
// delete tokens: the old rule (any INVALID_ARGUMENT) could wipe every student in one bad run.
export function isDeadToken(status, text) {
  if (status === 404 || text.includes('UNREGISTERED')) return true;
  return status === 400 && /registration token/i.test(text);
}

// Short, token-free error label for logs and the test answer.
export function errorLabel(status, text) {
  const m = text.match(/"status"\s*:\s*"([A-Z_]+)"/);
  const code = text.match(/"errorCode"\s*:\s*"([A-Z_]+)"/);
  return `${status} ${code ? code[1] : m ? m[1] : text.slice(0, 60).replace(/[^\w .:-]/g, '')}`;
}

// SQL 129: a Night Battle reminder (kind 'nb') is HIGH priority on the HIGH-importance channel night_battle_v2 (the
// app's own Night Battle channel), lives 30 minutes (useless after the start), one per night (tag kl_nb) and carries
// day + source so the app drops its own alarm for that night. A tap opens the Night Battle lobby (app: pushTarget
// kind 'nb' -> '/nb'). Every other kind is unchanged.
// SQL 125: a Ramadan combined channel push has a 'channels' LIST and no 'channel': tag kl_ch_multi (never
// "kl_ch_undefined"), data {kind:'channel'} only -> the app opens Home (see test/worker.test.mjs E).
function tagOf(m) {
  if (m.kind === 'test') return 'kl_test';
  if (m.kind === 'nb') return 'kl_nb';
  if (m.kind === 'channel') return m.channel ? `kl_ch_${m.channel}` : 'kl_ch_multi';
  return 'kl_study';
}

export function fcmMessage(token, m) {
  const nb = m.kind === 'nb';
  return {
    message: {
      token,
      notification: { title: m.title, body: m.body },
      // SQL 85: a comeback push may carry a bac question for the app to open (ids only, never text).
      // SQL 105: a channel push carries its channel id (the app opens that channel).
      data: {
        kind: String(m.kind || 'comeback'),
        ...(m.question_id != null ? { question_id: String(m.question_id) } : {}),
        ...(m.channel ? { channel: String(m.channel) } : {}),
        ...(nb ? { source: 'server', ...(m.day ? { day: String(m.day) } : {}) } : {}),
        ...(m.test === true ? { test: '1' } : {}),
      },
      android: {
        priority: 'high',
        ttl: m.kind === 'test' ? '600s' : nb ? '1800s' : '21600s',
        // one notification per channel; never replaces the study reminder
        notification: nb
          ? { channel_id: 'night_battle_v2', icon: 'ic_stat_kampuslink', tag: tagOf(m), notification_priority: 'PRIORITY_HIGH' }
          : { channel_id: 'study_reminders', icon: 'ic_stat_kampuslink', tag: tagOf(m) },
      },
    },
  };
}

async function sendAll(env, list) {
  const sa = JSON.parse(env.FCM_SA);
  const access = await googleToken(sa);
  const dead = [];
  const errors = [];
  let sent = 0, failed = 0;
  for (const m of list) {
    for (const token of m.tokens || []) {
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
        method: 'POST',
        headers: { authorization: `Bearer ${access}`, 'content-type': 'application/json' },
        body: JSON.stringify(fcmMessage(token, m)),
      });
      if (res.ok) { sent++; continue; }
      failed++;
      const txt = await res.text();
      if (isDeadToken(res.status, txt)) dead.push(token);
      if (errors.length < 5) errors.push(errorLabel(res.status, txt));
    }
  }
  if (dead.length) await rpc(env, 'push_dead_tokens', { p_tokens: dead });
  return { sent, failed, dead: dead.length, errors };
}

async function run(env) {
  const batch = await rpc(env, 'push_batch', { p_limit: 300 });
  if (!Array.isArray(batch) || batch.length === 0) return { sent: 0, failed: 0, dead: 0, errors: [] };
  // circuit breaker (SQL 113): a kind above its cap in one run is paused, the others go out
  let cfg = null;
  try { cfg = await rpc(env, 'autopilot_watch_state', {}); } catch { cfg = null; } // 113 not run yet: no caps
  const cb = circuitBreak(batch, cfg?.config?.push_kind_caps, cfg?.config?.push_paused_kinds);
  for (const kind of cb.pauseNow) {
    try { await rpc(env, 'autopilot_pause_push_kind', { p_kind: kind }); } catch (e) { console.error('kl-push pause', String(e)); }
    await alertOnce(env, rpc, `paused:${kind}`, `Push spike: ${cb.counts[kind]} "${kind}" pushes in one 15-min run (above the safe limit). That kind is PAUSED; all other pushes continue. Tell Claude: it is switched back on in app_config push_paused_kinds after a check.`);
  }
  const r = cb.send.length ? await sendAll(env, cb.send) : { sent: 0, failed: 0, dead: 0, errors: [] };
  return { ...r, held: cb.skipped };
}

const TEST_TEXT = {
  ar: 'تجربة: الإشعارات تعمل ✓',
  en: 'Test: notifications work ✓',
  fr: 'Test : les notifications marchent ✓',
};

async function testPush(env, userId, via) {
  const t = await rpc(env, 'push_test_targets', { p_user: userId, p_via: via });
  if (!t || !t.ok) return { ok: false, error: (t && t.error) || 'server' };
  const list = t.targets.map((x) => ({
    tokens: x.tokens, kind: 'test', title: 'KampusLink', body: TEST_TEXT[x.lang] || TEST_TEXT.fr,
  }));
  if (list.every((x) => !x.tokens || x.tokens.length === 0)) return { ok: false, error: 'no_token' };
  const r = await sendAll(env, list);
  return { ok: r.sent > 0, ...r };
}

// SQL 69: `select public.push_test_now();` in the Supabase SQL editor -> sent here at the next cron run,
// result written back to kl_push_test_requests.result. Without SQL 69 this does nothing.
async function sqlTests(env) {
  let due;
  try {
    due = await rpc(env, 'push_test_due', {});
  } catch (e) {
    if (!String(e).includes(' 404 ')) console.error('kl-push sql test', String(e));
    return;
  }
  if (!due || !Array.isArray(due.ids) || due.ids.length === 0) return;
  let result;
  try {
    const list = (due.targets || []).map((x) => ({
      tokens: x.tokens, kind: 'test', title: 'KampusLink', body: TEST_TEXT[x.lang] || TEST_TEXT.fr,
    }));
    if (list.every((x) => !x.tokens || x.tokens.length === 0)) {
      result = 'not sent: no_token (this phone has no push token: reminders ON in the app, then Home button)';
    } else {
      const r = await sendAll(env, list);
      result = `sent ${r.sent}, failed ${r.failed}, removed ${r.dead}${r.errors.length ? ': ' + r.errors.join(', ') : ''}`;
    }
  } catch (e) {
    result = `error: ${String(e).slice(0, 200)}`;
  }
  console.log('kl-push sql test', result);
  await rpc(env, 'push_test_done', { p_ids: due.ids, p_result: result }).catch((e) => console.error('kl-push sql test done', String(e)));
}

// The student's Supabase access token -> user id (Supabase Auth checks it), or null.
async function userFromJwt(env, jwt) {
  if (!jwt || jwt.length < 20) return null;
  const res = await fetch(`${env.SB_URL}/auth/v1/user`, {
    headers: { apikey: sbSecret(env), authorization: `Bearer ${jwt}` },
  });
  if (!res.ok) return null;
  const u = await res.json();
  return typeof u.id === 'string' ? u.id : null;
}

function sameText(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length || a.length < 24) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json' } });

// SQL 77: the nightly streak close (00:10 Algiers = 23:10 UTC, Algeria has no summer time). One call a night;
// while the new streak rule is off it answers {"skipped": ...} and changes nothing.
export const CLOSE_CRON = '10 23 * * *';

async function closeDay(env) {
  const r = await rpc(env, 'streak_close_day', {});
  console.log('kl-push streak close', JSON.stringify(r));
  return r;
}

// Notifications V2 (NOTIF_V2_DECISIONS.md): the cron runs every 5 min (same number of cron triggers). The old jobs
// (autopilot, SQL test pushes, push_batch) keep their 15-min rhythm: they run only on the :00/:15/:30/:45 runs.
// mode off    -> today's behaviour + the founder's v2 test buttons only.   shadow -> + v2 plans and logs (sends only tests).
// mode on     -> v2 sends; push_batch is not called (the old path stays intact for "mode off" = rollback).
// The mode is read every run. Read error -> the last mode seen (Outbox memory), else off.
export function isQuarterTick(event) {
  if (!event || event.scheduledTime == null) return true; // a run by hand / the old tests
  return algiersOf(Number(event.scheduledTime)).minute % 15 === 0;
}

async function notifConfig(env) {
  const box = outbox(env);
  try {
    const conf = await readConfig(env);
    if (box) await box.set('mode', conf.mode).catch(() => null);
    return conf;
  } catch (e) {
    let mode = 'off';
    if (box) mode = (await box.get('mode').catch(() => null)) || 'off';
    if (env.SB_URL) console.error('kl-push config', String(e).slice(0, 120), '-> mode', mode);
    return { mode, cfg: {}, paused: [], fallback: true };
  }
}

export default {
  async scheduled(event, env, ctx) {
    if (event && event.cron === CLOSE_CRON) {
      // the buddy flames run even when the streak close fails, and never make it fail
      try {
        await closeDay(env); // a failure throws: the run shows as failed in the dashboard
      } finally {
        console.log('kl-push buddy night', JSON.stringify(await buddyNight(env, rpc)));
      }
      return;
    }
    const quarter = isQuarterTick(event);
    const conf = await notifConfig(env);
    let v2 = null;
    // v2: shadow / on = the full run; off = only founder test rows (needs the OUTBOX binding = the v2 deploy)
    if (!conf.fallback && (conf.mode !== 'off' || env.OUTBOX)) {
      const nowMs = event && event.scheduledTime != null ? Number(event.scheduledTime) : Date.now();
      v2 = v2Tick(env, conf, { rpc, nowMs }).then((l) => console.log('kl-push v2', JSON.stringify(l)))
        .catch((e) => console.error('kl-push v2 run', String(e).slice(0, 200)));
    }
    if (!quarter) { await v2; return; }
    // Autopilot beside the push job: never waits for it, never fails it (autopilot.js)
    const auto = autopilotTick(env, rpc).then((l) => console.log('kl-push autopilot', JSON.stringify(l)));
    if (ctx && ctx.waitUntil) ctx.waitUntil(auto);
    // once a night: GitHub jobs that GitHub switched off go on again; a missing backup / database autopilot is started (slim.js)
    const keep = keepalive(env, rpc, new Date()).then((l) => l && console.log('kl-push keepalive', JSON.stringify(l))).catch((e) => console.error('kl-push keepalive', String(e?.name || 'error')));
    if (ctx && ctx.waitUntil) ctx.waitUntil(keep);
    await sqlTests(env); // first, so a broken reminder run never hides the founder's test result
    if (conf.mode === 'on') { await v2; return; } // v2 sends; the old push_batch is not called
    const r = await run(env).catch((e) => {
      console.error('kl-push error', String(e));
      throw e; // the cron run shows as failed in the dashboard
    });
    await v2;
    console.log('kl-push', JSON.stringify(r));
    if (r.failed > 0 && r.sent === 0) {
      console.error('kl-push all sends failed', JSON.stringify(r.errors));
      throw new Error(`all ${r.failed} sends failed: ${r.errors.join(', ')}`);
    }
  },
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'POST' && (url.pathname === '/test' || url.pathname === '/admin-test')) {
      try {
        let userId = null;
        let via = 'app';
        if (url.pathname === '/admin-test') {
          if (!sameText(request.headers.get('x-admin-token'), env.ADMIN_TOKEN)) return json({ ok: false, error: 'forbidden' }, 403);
          via = 'pc';
        } else {
          const auth = request.headers.get('authorization') || '';
          userId = await userFromJwt(env, auth.replace(/^Bearer\s+/i, ''));
          if (!userId) return json({ ok: false, error: 'signed_out' }, 401);
        }
        const r = await testPush(env, userId, via);
        console.log('kl-push test', via, JSON.stringify({ ok: r.ok, sent: r.sent, failed: r.failed, error: r.error, errors: r.errors }));
        return json(r);
      } catch (e) {
        console.error('kl-push test error', String(e));
        return json({ ok: false, error: 'server', detail: String(e).slice(0, 120) }, 500);
      }
    }
    return new Response('kl-push ok', { headers: { 'content-type': 'text/plain' } });
  },
};
