// kl-challenge: «تحدَّ صديقًا» - challenge a friend (launch job 6).
//
//   POST /v1/challenges                {title, subject, chapter, items: [{module_id, lesson_id, question_id}], score, seconds}
//        -> {code, url, expires_at}      the creator played first; their score is the first result
//   GET  /v1/challenges/<code>         -> the challenge with its questions (to play, also offline) + results
//   GET  /v1/challenges/<code>/preview -> public, NO questions: title, subject, size, creator + score (landing page)
//   POST /v1/challenges/<code>/score   {score, seconds} -> one result per player (a second one is ignored)
//   Authorization: Bearer <Supabase login token> (all but /preview). Guests work too.
//
// Why Cloudflare, not a Supabase table: invite links are opened by many people (link previews, the landing page,
// friends without the app); those reads must never reach Supabase. One Durable Object per challenge keeps its
// results exact. Supabase is called only to read the player's username (get_me) when they create or play, and the
// public content list (daily5_sources, cached 1 h).
// Honest + safe for minors: NO free text anywhere. The app sends only question ids; this Worker reads each question
// from the published, reviewed lesson files on the CDN. Titles come from a fixed list. Real scores only; no bots;
// no wilaya; a challenge lives 48 h.

import { userOf } from './auth.js';
import { corsFetch } from './cors.js';

export const TTL_MS = 48 * 3600_000;
export const TITLES = ['beat_me', 'chapter_check', 'bac_warmup', 'quick_five', 'revision_duel'];
const SUBJECTS = ['maths', 'physics', 'chemistry', 'svt', 'historyGeo', 'philosophy', 'english', 'general',
  'arabic', 'french', 'islamic', 'tamazight', 'mixed'];
/// founder 9 Dec: 5 to 40 questions (the app offers 5/10/20/30/40 behind p2_challenge_40 and may cap to what exists).
export const MIN_ITEMS = 5, MAX_ITEMS = 40;
const CDN = 'https://files.kampus-link.com/';
const CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I/L
export const CODE = /^[A-HJ-NP-Z2-9]{6}$/;

const json = (body, status = 200, cache = 'private, no-store', extra = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': cache, ...extra },
  });
// the landing page on kampus-link.com reads the public preview from the browser
const CORS = { 'access-control-allow-origin': '*' };

export function newCode(rand = crypto.getRandomValues(new Uint8Array(6))) {
  return [...rand].map((b) => CODE_ALPHABET[b % CODE_ALPHABET.length]).join('');
}

async function hashUser(uid, salt) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${salt}:${uid}`));
  return [...new Uint8Array(d).slice(0, 12)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// ------------------------------------------------------------------ questions from the published content

let sourcesCache = { at: 0, modules: {} };

/// Supabase key migration (9 Dec): the new public key (sb_publishable_...) is not a JWT, so it goes in `apikey`
/// only. A legacy JWT key (eyJ...) is also sent as Bearer, as before.
export function publicKeyHeaders(key) {
  const h = { apikey: key, 'content-type': 'application/json' };
  if (String(key || '').startsWith('eyJ')) h.authorization = `Bearer ${key}`;
  return h;
}

export async function modulePaths(env, fetchImpl, { fresh = false } = {}) {
  if (!fresh && Date.now() - sourcesCache.at < 3600_000 && Object.keys(sourcesCache.modules).length) return sourcesCache.modules;
  const r = await fetchImpl(`${env.SB_URL}/rest/v1/rpc/daily5_sources`, {
    method: 'POST',
    headers: publicKeyHeaders(env.SB_ANON),
    body: '{}',
  });
  if (!r.ok) return sourcesCache.modules;
  const d = await r.json();
  const modules = {};
  for (const list of Object.values(d.streams || {})) {
    for (const m of list || []) modules[m.module_id] = { path: m.cdn_path, subject: m.subject };
  }
  sourcesCache = { at: Date.now(), modules };
  return modules;
}

const pick = (t) => (t && typeof t === 'object' ? t : {});

/// The questions, read from the CDN (null = one of them is not published / not usable).
export async function loadQuestions(items, env, fetchImpl, cdnJson) {
  const modules = await modulePaths(env, fetchImpl);
  // one read per file per request (40 questions of one lesson = 2 reads, not 80: Worker subrequest limit)
  const seen = new Map();
  const read = (path) => { if (!seen.has(path)) seen.set(path, cdnJson(path)); return seen.get(path); };
  const out = [];
  for (const it of items) {
    const mod = modules[it.module_id];
    if (!mod) return null;
    const man = await read(mod.path);
    const lesson = (man?.lessons || []).find((l) => l.id === it.lesson_id);
    if (!lesson) return null;
    const blob = await read(lesson.path);
    const q = (blob?.questions || []).find((x) => x.id === it.question_id);
    if (!q || q.figure || q.option_figures) return null;
    const ar = pick(q.i18n?.ar);
    const en = pick(q.i18n?.en);
    const opts = Array.isArray(ar.options) ? ar.options : [];
    if (opts.length < 2 || opts.length > 6 || !Number.isInteger(q.correct_index) || !ar.prompt) return null;
    out.push({
      question_id: q.id, lesson_id: lesson.id, module_id: it.module_id, correct: q.correct_index,
      ar: { prompt: ar.prompt, options: opts, solution: ar.explanation || '' },
      ...(Array.isArray(en.options) && en.options.length === opts.length
        ? { en: { prompt: en.prompt || '', options: en.options, solution: en.explanation || '' } } : {}),
    });
  }
  return out;
}

/// Same option order for every player of a challenge (pools often keep the right answer first).
export function shuffleFor(code, questions) {
  let seed = [...code].reduce((a, c) => (a * 31 + c.charCodeAt(0)) >>> 0, 7);
  const rnd = () => ((seed = (seed * 1103515245 + 12345) >>> 0) / 2 ** 32);
  return questions.map((q) => {
    const idx = q.ar.options.map((_, i) => i);
    for (let i = idx.length - 1; i > 0; i--) {
      const j = Math.floor(rnd() * (i + 1));
      [idx[i], idx[j]] = [idx[j], idx[i]];
    }
    const reorder = (t) => t && { ...t, options: idx.map((i) => t.options[i]) };
    return { ...q, ar: reorder(q.ar), ...(q.en ? { en: reorder(q.en) } : {}), correct: idx.indexOf(q.correct),
             option_order: idx };
  });
}

// ------------------------------------------------------------------ one challenge = one Durable Object

export class ChallengeDO {
  constructor(ctx) {
    this.s = ctx.storage;
  }

  async fetch(request) {
    const b = await request.json();
    const c = await this.s.get('c');
    if (b.op === 'create') {
      if (c) return json({ error: 'exists' }, 409);
      const doc = { ...b.doc, results: [b.first] };
      await this.s.put('c', doc);
      await this.s.setAlarm(Date.now() + TTL_MS + 7 * 24 * 3600_000); // data gone a week after it ends
      return json(doc);
    }
    if (!c) return json({ error: 'not_found' }, 404);
    if (b.op === 'get') return json(c);
    if (b.op === 'score') {
      if (Date.now() > Date.parse(c.expires_at)) return json({ error: 'expired', challenge: c }, 410);
      if (!c.results.some((r) => r.player === b.result.player)) {
        c.results.push(b.result);
        await this.s.put('c', c);
      }
      return json(c);
    }
    return json({ error: 'bad_op' }, 400);
  }

  async alarm() {
    await this.s.deleteAll();
  }
}

// ------------------------------------------------------------------ the Worker

/// What a player sees: names + scores (theirs marked), never another player's id.
export function view(c, me, withQuestions) {
  const expired = Date.now() > Date.parse(c.expires_at);
  return {
    code: c.code, title: c.title, subject: c.subject, chapter: c.chapter, size: c.questions.length,
    expires_at: c.expires_at, expired,
    creator: { name: c.results[0].name, score: c.results[0].score },
    results: c.results.map((r) => ({ name: r.name, score: r.score, seconds: r.seconds, me: r.player === me })),
    ...(withQuestions ? { questions: c.questions } : {}),
  };
}

async function username(token, env, fetchImpl) {
  try {
    const r = await fetchImpl(`${env.SB_URL}/rest/v1/rpc/get_me`, {
      method: 'POST',
      headers: { apikey: env.SB_ANON, authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: '{}',
    });
    if (!r.ok) return null;
    const me = await r.json();
    return typeof me?.username === 'string' && me.username ? me.username : null;
  } catch {
    return null;
  }
}

/// Notifications V2: a friend (not the creator) finished -> kl-push PushEvents (service binding PUSH, never public
/// HTTP). Usernames and scores only. Fire and forget: a push problem never changes the answer. No binding = nothing.
export function resultEvent(c, me, name, score) {
  const creator = c.results[0];
  if (!c.creator_uid || !creator || creator.player === me) return null;
  return { creator: c.creator_uid, code: c.code, friend: name, their: score, mine: creator.score, n: c.questions.length,
    at: new Date().toISOString() };
}

function resultPush(env, deps, c, me, name, score) {
  const evt = resultEvent(c, me, name, score);
  if (!evt || !env.PUSH || typeof env.PUSH.challengeFinished !== 'function') return;
  const p = Promise.resolve().then(() => env.PUSH.challengeFinished(evt)).catch(() => null);
  if (deps.waitUntil) deps.waitUntil(p);
}

export async function handle(request, env, deps = {}) {
  const fetchImpl = deps.fetch || fetch;
  const cdnJson = deps.cdnJson || (async (path) => {
    const r = await fetchImpl(CDN + path, { cf: { cacheTtl: 3600 } });
    return r.ok ? r.json() : null;
  });
  const stub = (code) => (deps.stub ? deps.stub(code) : env.CHALLENGE.get(env.CHALLENGE.idFromName(code)));
  const call = async (code, payload) => {
    const r = await stub(code).fetch('https://do/', { method: 'POST', body: JSON.stringify(payload) });
    return [await r.json(), r.status];
  };
  const url = new URL(request.url);
  const parts = url.pathname.split('/').filter(Boolean); // v1 challenges <code> [preview|score]
  if (parts[0] !== 'v1' || parts[1] !== 'challenges') return json({ error: 'not_found' }, 404);
  const code = parts[2];

  // public preview (landing page): no questions, no login, cached a minute at the edge
  if (request.method === 'GET' && code && parts[3] === 'preview') {
    if (!CODE.test(code)) return json({ error: 'not_found' }, 404, 'private, no-store', CORS);
    const [c, s] = await call(code, { op: 'get' });
    if (s !== 200) return json({ error: 'not_found' }, 404, 'private, no-store', CORS);
    return json(view(c, null, false), 200, 'public, max-age=60', CORS);
  }

  const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const uid = await userOf(token, env, fetchImpl, deps.keys || null);
  if (!uid) return json({ error: 'signed_out' }, 401);
  const me = await hashUser(uid, env.SALT || 'kl');

  if (request.method === 'POST' && !code) {
    let b;
    try {
      b = await request.json();
    } catch {
      return json({ error: 'bad_request' }, 400);
    }
    const items = Array.isArray(b.items) ? b.items : [];
    if (!(items.length >= MIN_ITEMS && items.length <= MAX_ITEMS) || !TITLES.includes(b.title) || !SUBJECTS.includes(b.subject)
        || !Number.isInteger(b.score) || b.score < 0 || b.score > items.length
        || items.some((it) => !Number.isInteger(it?.module_id) || !Number.isInteger(it?.lesson_id)
                              || !Number.isInteger(it?.question_id))
        || new Set(items.map((it) => it.question_id)).size !== items.length) {
      return json({ error: 'bad_request' }, 400);
    }
    const name = await username(token, env, fetchImpl);
    if (!name) return json({ error: 'no_username' }, 403);
    const questions = await loadQuestions(items, env, fetchImpl, cdnJson);
    if (!questions) return json({ error: 'not_published' }, 422);
    const code2 = deps.code || newCode();
    const doc = {
      code: code2, title: b.title, subject: b.subject, chapter: Number.isInteger(b.chapter) ? b.chapter : null,
      created_at: new Date().toISOString(), expires_at: new Date(Date.now() + TTL_MS).toISOString(),
      questions: shuffleFor(code2, questions),
    };
    const first = { player: me, name, score: b.score, seconds: Number.isInteger(b.seconds) ? b.seconds : null };
    // Notifications V2: the creator's account id stays inside this Durable Object (never in an answer: view() does
    // not show it) so kl-push can tell the creator when a friend finishes. Challenges made before have none = no push.
    doc.creator_uid = uid;
    const [c, s] = await call(code2, { op: 'create', doc, first });
    if (s !== 200) return json({ error: 'try_again' }, 503);
    return json({ code: code2, url: `https://kampus-link.com/c/${code2}`, expires_at: c.expires_at, challenge: view(c, me, true) });
  }

  if (!code || !CODE.test(code)) return json({ error: 'not_found' }, 404);
  if (request.method === 'GET' && !parts[3]) {
    const [c, s] = await call(code, { op: 'get' });
    if (s !== 200) return json({ error: 'not_found' }, 404);
    return json(view(c, me, true));
  }
  if (request.method === 'POST' && parts[3] === 'score') {
    let b;
    try {
      b = await request.json();
    } catch {
      return json({ error: 'bad_request' }, 400);
    }
    const name = await username(token, env, fetchImpl);
    if (!name) return json({ error: 'no_username' }, 403);
    const [c0, s0] = await call(code, { op: 'get' });
    if (s0 !== 200) return json({ error: 'not_found' }, 404);
    if (!Number.isInteger(b.score) || b.score < 0 || b.score > c0.questions.length) return json({ error: 'bad_request' }, 400);
    const [c, s] = await call(code, {
      op: 'score', result: { player: me, name, score: b.score, seconds: Number.isInteger(b.seconds) ? b.seconds : null },
    });
    if (s === 410) return json({ error: 'expired', challenge: view(c.challenge, me, false) }, 410);
    if (s === 200 && c.results.length > c0.results.length) resultPush(env, deps, c, me, name, b.score);
    return json(view(c, me, false), s);
  }
  return json({ error: 'not_found' }, 404);
}

export default {
  // CORS for the website (cors.js): OPTIONS answered, our site can read the answers
  fetch: corsFetch((request, env, ctx) => handle(request, env, ctx && ctx.waitUntil ? { waitUntil: (p) => ctx.waitUntil(p) } : {})),
};
