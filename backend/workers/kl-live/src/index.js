// Worker kl-live: KampusLink Live (LIVE_DESIGN.md section 5).
// Public CDN bucket (CONTENT) only gets files without user ids or hidden answers (live/last.json, live/prep/*).
// Games with answers and results with user ids live in the PRIVATE bucket.
import { LiveHost } from './host.js';
import { LiveShard } from './shard.js';
import { LeagueDO } from './league_do.js';
import { verifyUser } from './auth.js';
import { upcoming } from './schedule.js';
import { REPLAY_HOURS, replayPayload, withSolutions } from './replay.js';

export { LiveHost, LiveShard, LeagueDO };

const league = (env, name = 'se') => env.LEAGUE.get(env.LEAGUE.idFromName(name));

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'authorization, content-type' };

function json(obj, status = 200, extra = {}) {
  return new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json', ...CORS, ...extra } });
}

export function shardOf(uid, n) {
  let h = 2166136261;
  for (let i = 0; i < uid.length; i++) { h ^= uid.charCodeAt(i); h = Math.imul(h, 16777619); }
  return (h >>> 0) % n;
}

function shardCount(env) { return Math.max(1, Number(env.SHARDS || 4)); }

function safeEq(a, b) {
  if (!a || !b || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

async function cached(request, ttl, make) {
  const cache = caches.default;
  const key = new Request(new URL(request.url).toString(), { method: 'GET' });
  const hit = await cache.match(key);
  if (hit) return hit;
  const res = await make();
  if (res.status === 200) {
    const copy = new Response(res.body, res);
    copy.headers.set('cache-control', `public, max-age=${ttl}`);
    await cache.put(key, copy.clone());
    return copy;
  }
  return res;
}

async function readJson(bucket, key) {
  const o = await bucket.get(key);
  return o ? o.json() : null;
}

async function nextGame(env, stream) {
  const sched = (await readJson(env.PRIVATE, 'live/schedule.json')) || { games: [] };
  const now = Date.now();
  const games = upcoming(sched.games, now, stream);
  const g = games[0];
  if (!g) return { next: null };
  return { next: { id: g.id, starts_at: g.starts_at, subject: g.subject, chapters: g.chapters || [], grand: !!g.grand,
    golden_teaser: g.golden_teaser || null, streams: g.streams || null, n: g.n || null }, after: games[1] ? { id: games[1].id, starts_at: games[1].starts_at,
    subject: games[1].subject, chapters: games[1].chapters || [] } : null, server_now: now };
}

const resultsCache = new Map(); // gameId -> { at, data }
const gameCache = new Map(); // gameId -> { at, data } (game files WITH answers: memory only, never public)

async function cachedPrivate(env, cache, key, gameId) {
  let c = cache.get(gameId);
  if (!c || Date.now() - c.at > 600000) {
    const data = await readJson(env.PRIVATE, key);
    if (!data) return null;
    c = { at: Date.now(), data };
    if (cache.size > 10) cache.clear();
    cache.set(gameId, c);
  }
  return c.data;
}

const resultsOf = (env, gameId) => cachedPrivate(env, resultsCache, `live/results/${gameId}.json`, gameId);
const gameOf = (env, gameId) => cachedPrivate(env, gameCache, `live/games/${gameId}.json`, gameId);

// Night Battle replay: questions + answers + solutions, only after the game ended and until replay_until.
async function replay(env, gameId) {
  const results = await resultsOf(env, gameId);
  const game = await gameOf(env, gameId);
  return replayPayload(game, results, Date.now(), Number(env.REPLAY_HOURS) || REPLAY_HOURS);
}

async function report(env, gameId, uid) {
  const d = await resultsOf(env, gameId);
  if (!d) return null;
  const row = d.rows[uid];
  if (!row) return { played: false, game_id: gameId, n: d.n };
  return { played: true, game_id: gameId, subject: d.subject, n: d.n, rank: row.r, score: row.s, correct: row.c,
    golden: row.gd, rounds: row.rd, missed: await missedWithSolutions(env, gameId, row.m.map((i) => d.questions[i])) };
}

async function missedWithSolutions(env, gameId, missed) {
  if (missed.every((q) => q && q.sol !== undefined)) return missed;
  return withSolutions(missed, await gameOf(env, gameId).catch(() => null));
}

async function admin(request, env, parts) {
  const auth = request.headers.get('authorization') || '';
  if (!safeEq(auth.replace(/^Bearer\s+/i, ''), env.ADMIN_TOKEN || '')) return json({ error: 'forbidden' }, 403);
  const [, , , action, id] = parts; // /live/admin/<action>/<id>
  const host = (g) => env.LIVE_HOST.get(env.LIVE_HOST.idFromName(g));
  if (action === 'schedule' && request.method === 'GET') {
    return json((await readJson(env.PRIVATE, 'live/schedule.json')) || { games: [] });
  }
  if (action === 'schedule' && request.method === 'PUT') {
    const body = await request.json();
    if (!Array.isArray(body.games)) return json({ error: 'games[] required' }, 400);
    await env.PRIVATE.put('live/schedule.json', JSON.stringify(body));
    return json({ ok: true, games: body.games.length });
  }
  if (action === 'game' && id && request.method === 'PUT') {
    const g = await request.json();
    g.id = id;
    if (!Array.isArray(g.questions) || !g.questions.length) return json({ error: 'questions[] required' }, 400);
    for (const q of g.questions) {
      if (!q.text || !Array.isArray(q.opts) || q.opts.length !== 4 || !(q.correct >= 0 && q.correct <= 3) || !q.round) {
        return json({ error: 'bad question', q: q.id }, 400);
      }
    }
    await env.PRIVATE.put(`live/games/${id}.json`, JSON.stringify(g));
    return json({ ok: true, id, questions: g.questions.length });
  }
  if (action === 'game' && id && request.method === 'GET') {
    return json((await readJson(env.PRIVATE, `live/games/${id}.json`)) || { error: 'not_found' });
  }
  if (action === 'arm' && id && request.method === 'POST') {
    const g = await readJson(env.PRIVATE, `live/games/${id}.json`);
    if (!g) return json({ error: 'game file missing' }, 404);
    const body = await request.json().catch(() => ({}));
    if (body.starts_at) g.starts_at = body.starts_at; // tests: start in N seconds
    if (body.speed) g.speed = body.speed;
    g.shards = shardCount(env);
    return json(await host(id).arm(g));
  }
  if (action === 'status' && id) return json(await host(id).status());
  if (action === 'seasons' && request.method === 'PUT') {
    const body = await request.json();
    if (!Array.isArray(body.seasons)) return json({ error: 'seasons[] required' }, 400);
    return json(await league(env, id || 'se').setSeasons(body.seasons));
  }
  if (action === 'rollover' && request.method === 'POST') {
    const body = await request.json().catch(() => ({}));
    return json(await league(env, id || 'se').rollover(body.ts || Date.now()));
  }
  if (action === 'league' && request.method === 'GET') {
    const lg = league(env, id || 'se');
    const u = new URL(request.url).searchParams.get('u');
    return json(u ? await lg.me(u, Number(new URL(request.url).searchParams.get('ts')) || Date.now()) : await lg.stats());
  }
  return json({ error: 'unknown admin action' }, 404);
}

// FREE plan: the account already uses its 5 cron triggers, so the Monday rollover cannot be a cron.
// Instead the first request of a new Algiers week runs it (LeagueDO.rollover is idempotent per week: later
// calls answer "skipped"). Checked at most once per 10 minutes per Worker instance.
let lastRolloverCheck = 0;
function weeklyRollover(env, ctx) {
  const now = Date.now();
  if (now - lastRolloverCheck < 600000 || !ctx) return;
  lastRolloverCheck = now;
  ctx.waitUntil(league(env).rollover(now)
    .then((r) => { if (!r.skipped) console.log('rollover', JSON.stringify(r)); })
    .catch((e) => { lastRolloverCheck = 0; console.log('rollover failed', String(e)); }));
}

export default {
  // Monday 00:00 Algiers = Sunday 23:00 UTC: settle the week, build new groups.
  async scheduled(event, env, ctx) {
    ctx.waitUntil(league(env).rollover(Date.now() + 60000).then((r) => console.log('rollover', JSON.stringify(r))));
  },

  async fetch(request, env, ctx) {
    if (request.method === 'OPTIONS') return new Response(null, { headers: CORS });
    weeklyRollover(env, ctx);
    const url = new URL(request.url);
    const parts = url.pathname.split('/').filter(Boolean); // ['live', ...]
    if (parts[0] !== 'live') return json({ error: 'not_found' }, 404);
    try {
      if (parts[1] === 'admin') return await admin(request, env, ['', ...parts]);
      if (parts[1] === 'next' && request.method === 'GET') {
        const st = url.searchParams.get('stream');
        if (st && !/^[a-z]{1,8}$/.test(st)) return json({ error: 'bad stream' }, 400);
        return cached(request, 30, async () => json(await nextGame(env, st)));
      }
      if (parts[1] === 'league' && parts[2] === 'me' && request.method === 'GET') {
        const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
        const uid = await verifyUser(token, env);
        if (!uid) return json({ error: 'auth' }, 401);
        return json(await league(env).me(uid));
      }
      if (parts[1] === 'last' && request.method === 'GET') {
        return cached(request, 60, async () => json((await readJson(env.CONTENT, 'live/last.json')) || { game_id: null }));
      }
      const gameId = parts[1];
      if (!gameId || !/^[a-z0-9-]{3,64}$/.test(gameId)) return json({ error: 'bad game id' }, 400);
      if (parts[2] === 'ws') {
        if (request.headers.get('Upgrade') !== 'websocket') return json({ error: 'expected websocket' }, 426);
        const u = url.searchParams.get('u') || '';
        if (!/^[A-Za-z0-9-]{8,64}$/.test(u)) return json({ error: 'bad user' }, 400);
        const k = shardOf(u, shardCount(env));
        const stub = env.LIVE_SHARD.get(env.LIVE_SHARD.idFromName(`${gameId}:${k}`));
        const fwd = new URL(request.url);
        fwd.searchParams.set('g', gameId); fwd.searchParams.set('k', String(k));
        return stub.fetch(new Request(fwd.toString(), request));
      }
      if (parts[2] === 'report' && request.method === 'GET') {
        const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
        const uid = await verifyUser(token, env);
        if (!uid) return json({ error: 'auth' }, 401);
        const r = await report(env, gameId, uid);
        return r ? json(r) : json({ error: 'not_ready' }, 404);
      }
      if (parts[2] === 'replay' && request.method === 'GET') {
        const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
        const uid = await verifyUser(token, env);
        if (!uid) return json({ error: 'auth' }, 401);
        const r = await replay(env, gameId);
        return json(r.body, r.status, r.status === 200 ? { 'cache-control': 'private, max-age=300' } : {});
      }
      return json({ error: 'not_found' }, 404);
    } catch (e) {
      console.log('kl-live error', String(e && e.stack || e));
      return json({ error: 'server' }, 500);
    }
  },
};
