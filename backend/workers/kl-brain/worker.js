// kl-brain: the Brain V1 collector (BRAIN_V1_DESIGN.md 3.1, 5 and 10). HTTP only: no cron, no Durable Object.
//
// POST /v1/events   Authorization: Bearer <the student's Supabase login token>   body: ndjson (one event per line)
// GET  /health      {ok:true}
//
// - The login token is checked like kl-home / kl-challenge (auth.js): ES256 tokens with Supabase's PUBLIC key (JWKS,
//   cached 1 hour); an older-format token is checked by Supabase auth (no database work). No other Supabase call.
// - Minors: the student id NEVER leaves this Worker. Files on R2 carry only the anonymous id
//   = HMAC-SHA256(secret BRAIN_ID_KEY, student id), hex, first 32 characters. No email, name, school or wilaya.
// - One R2 object per request (R2 has no append): brain/events/<YYYY-MM-DD UTC>/<anon id>/<ms>-<random>.ndjson
//   Kept 60 days by an R2 lifecycle rule on brain/events/ (README.md; founder sets it once).
// - Each line is checked: known kinds and sources only, numbers clamped, strings capped, unknown fields dropped.
//   A bad line is skipped and counted; the rest of the batch is kept.
// - Rate limit: 60 requests per anonymous id per hour, in memory per Worker instance (best effort, see README).
import { userOf } from './auth.js';
import { corsFetch } from './cors.js';

export const MAX_BYTES = 256 * 1024;
export const MAX_LINES = 500;
export const RATE_PER_HOUR = 60;
export const KINDS = ['answer', 'review', 'view', 'hint', 'video'];
export const SOURCES = ['plan', 'daily5', 'reels', 'game', 'night_battle', 'challenge', 'free'];
const MAX_TIME_MS = 600_000;
const DAY = 86_400_000;
const OLDEST_DAYS = 45; // the phone keeps events 30 days; older lines are skipped
const caps = { item: 64, ref: 128, skill_id: 32 };

const json = (body, status = 200, extra = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...extra },
  });

// ------------------------------------------------------------------ anonymous id

const hex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');

/// HMAC-SHA256(key, user id) as hex, first 32 characters. The key is used trimmed (a piped secret may end with a newline).
export async function anonId(userId, key) {
  const k = await crypto.subtle.importKey('raw', new TextEncoder().encode(String(key).trim()),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(String(userId)))).slice(0, 32);
}

// ------------------------------------------------------------------ R2 key

export function objectKey(anon, nowMs, rand) {
  const day = new Date(nowMs).toISOString().slice(0, 10);
  return `brain/events/${day}/${anon}/${nowMs}-${rand}.ndjson`;
}

const randomHex = () => hex(crypto.getRandomValues(new Uint8Array(6)));

// ------------------------------------------------------------------ one event line

const clamp = (n, lo, hi) => Math.min(hi, Math.max(lo, n));
const str = (v, cap) => (typeof v === 'string' || (typeof v === 'number' && Number.isFinite(v)) ? String(v).slice(0, cap) : null);

/// The cleaned event, or null when the line must be skipped. Unknown fields are dropped.
export function cleanEvent(o, nowMs = Date.now()) {
  if (!o || typeof o !== 'object' || Array.isArray(o)) return null;
  if (!KINDS.includes(o.kind) || !SOURCES.includes(o.source)) return null;
  const item = str(o.item, caps.item);
  if (!item) return null;
  const module_id = Number(o.module_id);
  if (!Number.isInteger(module_id) || module_id < 1 || module_id > 999_999) return null;

  let atMs = typeof o.at === 'number' ? o.at : typeof o.at === 'string' ? Date.parse(o.at) : NaN;
  if (!Number.isFinite(atMs) || atMs < nowMs - OLDEST_DAYS * DAY || atMs > nowMs + DAY) return null;

  let time_ms = 0;
  if (o.time_ms !== undefined && o.time_ms !== null) {
    if (typeof o.time_ms !== 'number' || !Number.isFinite(o.time_ms)) return null;
    time_ms = Math.round(clamp(o.time_ms, 0, MAX_TIME_MS));
  }

  const e = { kind: o.kind, item };
  const ref = str(o.ref, caps.ref);
  if (ref) e.ref = ref;
  e.module_id = module_id;
  const skill = str(o.skill_id, caps.skill_id);
  if (skill) e.skill_id = skill;
  if (typeof o.difficulty === 'number' && Number.isFinite(o.difficulty)) {
    e.difficulty = Math.round(clamp(o.difficulty, 0, 10) * 1000) / 1000;
  }
  e.time_ms = time_ms;
  for (const b of ['correct', 'hint_used', 'offline']) if (typeof o[b] === 'boolean') e[b] = o[b];
  e.source = o.source;
  e.at = new Date(atMs).toISOString();
  if (typeof o.tz === 'number' && Number.isFinite(o.tz)) e.tz = Math.round(clamp(o.tz, -840, 840)); // minutes
  return e;
}

/// { lines: cleaned ndjson lines, accepted, skipped } for a whole body (blank lines are ignored).
export function parseBody(text, nowMs = Date.now()) {
  const out = [];
  let skipped = 0;
  for (const raw of text.split('\n')) {
    const line = raw.trim();
    if (!line) continue;
    let e = null;
    try {
      e = cleanEvent(JSON.parse(line), nowMs);
    } catch {
      e = null;
    }
    if (e) out.push(JSON.stringify(e));
    else skipped++;
  }
  return { lines: out, accepted: out.length, skipped };
}

// ------------------------------------------------------------------ rate limit (in memory, per Worker instance)

export class RateLimiter {
  constructor(limit = RATE_PER_HOUR, maxKeys = 20_000) {
    this.limit = limit;
    this.maxKeys = maxKeys;
    this.m = new Map(); // anon -> { hour, n }
  }
  /// true when this request is allowed (and counted).
  hit(anon, nowMs = Date.now()) {
    const hour = Math.floor(nowMs / 3_600_000);
    let s = this.m.get(anon);
    if (!s || s.hour !== hour) {
      if (this.m.size >= this.maxKeys) this.prune(hour);
      s = { hour, n: 0 };
      this.m.set(anon, s);
    }
    if (s.n >= this.limit) return false;
    s.n++;
    return true;
  }
  prune(hour) {
    for (const [k, s] of this.m) if (s.hour !== hour) this.m.delete(k);
    if (this.m.size >= this.maxKeys) this.m.clear(); // still full: start over (best effort)
  }
}

const limiter = new RateLimiter();

// ------------------------------------------------------------------ handler

async function readBody(request) {
  const declared = Number(request.headers.get('content-length') || 0);
  if (declared > MAX_BYTES) return null;
  if (!request.body) return '';
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > MAX_BYTES) {
      try { await reader.cancel(); } catch { /* ignore */ }
      return null;
    }
    chunks.push(value);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const c of chunks) { all.set(c, at); at += c.byteLength; }
  return new TextDecoder().decode(all);
}

/// deps (tests): { fetch, keys, now, limiter, rand }
export async function handle(request, env, deps = {}) {
  const url = new URL(request.url);
  if (url.pathname === '/health') {
    return request.method === 'GET' ? json({ ok: true }) : json({ error: 'method' }, 405, { allow: 'GET' });
  }
  if (url.pathname !== '/v1/events') return json({ error: 'not_found' }, 404);
  if (request.method !== 'POST') return json({ error: 'method' }, 405, { allow: 'POST' });

  const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '').trim();
  const uid = token ? await userOf(token, env, deps.fetch || fetch, deps.keys || null) : null;
  if (!uid) return json({ error: 'auth' }, 401);
  if (!env.BRAIN_ID_KEY || !env.BRAIN) return json({ error: 'not_configured' }, 503);

  const anon = await anonId(uid, env.BRAIN_ID_KEY);
  const now = deps.now ? deps.now() : Date.now();
  if (!(deps.limiter || limiter).hit(anon, now)) return json({ error: 'rate_limited' }, 429, { 'retry-after': '3600' });

  const text = await readBody(request);
  if (text === null) return json({ error: 'too_big', max_bytes: MAX_BYTES }, 413);
  const nonBlank = text.split('\n').filter((l) => l.trim()).length;
  if (nonBlank > MAX_LINES) return json({ error: 'too_many_lines', max_lines: MAX_LINES }, 413);

  const { lines, accepted, skipped } = parseBody(text, now);
  if (accepted) {
    const key = objectKey(anon, now, deps.rand ? deps.rand() : randomHex());
    try {
      await env.BRAIN.put(key, lines.join('\n') + '\n', { httpMetadata: { contentType: 'application/x-ndjson' } });
    } catch {
      return json({ error: 'store' }, 503); // the phone keeps the batch and retries later
    }
  }
  return json({ ok: true, accepted, skipped });
}

export default {
  fetch: corsFetch((request, env) => handle(request, env)),
};
