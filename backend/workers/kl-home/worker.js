import { corsFetch } from './cors.js';
// kl-home: the student's home.json (launch job 4).
//
// GET /v1/home?lang=ar   Authorization: Bearer <the student's Supabase login token>
//
// - The login token is checked here with Supabase's public key (ES256, JWKS): no secret needed. A token in the
//   older format (HS256) is checked by Supabase itself during the one call below (it is just not cached).
// - Supabase stays light: ONE call per student (rpc get_home_state, SQL 101), then the answer is cached here for
//   15 minutes per student (Cloudflare cache, per data centre).
// - What the founder edits without an app update: v1/home/config.json in R2 (the files.kampus-link.com bucket):
//   extra spotlight slides and shelves, each optionally limited to streams and a time window.
// - Honest by design: counts only when real and >= 10 (smaller ones are removed, never shown as 0), no countdown
//   in days while the bac date is not confirmed, a new student sees only the first match (+ join channels when
//   channels are on). The app applies the same spotlight rules again (orderSpotlight).
// - Home v2 (app 1.4.1+): v2 shelves (hero hint, bac papers, seasonal, list rows ...) in the same `shelves` list,
//   cleaned by v2Shelf (known types, app routes only, items capped, rank hints clamped, counts honest).
// No cron (the 5 crons are used): nothing scheduled here.

export const CACHE_SECONDS = 900;
/// The 6 template pictures on R2 (tools/home/make_spotlight_images.py), no text in them.
export const IMG = (name) => `v1/home/img/${name}.webp`;
export const COUNT_FIELDS = ['players_registered', 'studying_now', 'count', 'seats_free', 'size', 'unread'];
const LANGS = ['ar', 'fr', 'en'];

const json = (body, status = 200, extra = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'private, no-store', ...extra },
  });

// ------------------------------------------------------------------ login token

const b64urlBytes = (s) => {
  const b = atob(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4));
  return Uint8Array.from(b, (c) => c.charCodeAt(0));
};
const b64urlJson = (s) => JSON.parse(new TextDecoder().decode(b64urlBytes(s)));

export function decodeJwt(token) {
  const parts = String(token || '').split('.');
  if (parts.length !== 3) return null;
  try {
    return { header: b64urlJson(parts[0]), payload: b64urlJson(parts[1]), parts };
  } catch {
    return null;
  }
}

let jwksCache = { at: 0, keys: [] };

async function jwks(env, fetchImpl) {
  if (Date.now() - jwksCache.at < 3600_000 && jwksCache.keys.length) return jwksCache.keys;
  const r = await fetchImpl(`${env.SB_URL}/auth/v1/.well-known/jwks.json`);
  if (!r.ok) return jwksCache.keys;
  const d = await r.json();
  jwksCache = { at: Date.now(), keys: Array.isArray(d.keys) ? d.keys : [] };
  return jwksCache.keys;
}

/// The student id when the token is a valid ES256 Supabase token, else null (=> not cached, Supabase decides).
export async function verifiedUser(token, env, now = Date.now(), fetchImpl = fetch, keys = null) {
  const t = decodeJwt(token);
  if (!t || t.header.alg !== 'ES256') return null;
  const p = t.payload;
  if (!p.sub || p.role !== 'authenticated' || !(p.exp * 1000 > now)) return null;
  const list = keys || (await jwks(env, fetchImpl));
  const jwk = list.find((k) => k.kid === t.header.kid) || (t.header.kid ? null : list[0]);
  if (!jwk) return null;
  try {
    const key = await crypto.subtle.importKey('jwk', jwk, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    const ok = await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      key,
      b64urlBytes(t.parts[2]),
      new TextEncoder().encode(`${t.parts[0]}.${t.parts[1]}`),
    );
    return ok ? String(p.sub) : null;
  } catch {
    return null;
  }
}

// ------------------------------------------------------------------ home.json

const inWindow = (item, now) =>
  (!item.ends_at || now < Date.parse(item.ends_at)) &&
  (!item.starts_at || item.type === 'live' || now >= Date.parse(item.starts_at));

const forStream = (item, stream) =>
  !Array.isArray(item.streams) || item.streams.length === 0 || item.streams.includes(stream || 'other');

/// Counts below 10 (or not numbers) are removed: the app draws nothing instead of a small or fake number.
export function realCounts(obj) {
  if (Array.isArray(obj)) return obj.map(realCounts);
  if (!obj || typeof obj !== 'object') return obj;
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (COUNT_FIELDS.includes(k)) {
      if (Number.isInteger(v) && v >= 10) out[k] = v;
    } else {
      out[k] = realCounts(v);
    }
  }
  return out;
}

const clean = ({ streams, ...rest }) => realCounts(rest);

// ------------------------------------------------------------------ Home v2 shelves (app 1.4.1+, brief B)
// Old apps skip shelf types they do not know, so v2 shelves travel in the same `shelves` list.
export const V2_TYPES = [
  'hero', 'quick_picks', 'tall_cards', 'list_rows', 'event', 'progress', 'bac_papers', 'continue',
  'ready_to_learn', 'review_soon', 'your_channels', 'friends_league', 'seasonal',
];
/// Most items a shelf may carry (the app draws no more than this anyway).
export const MAX_ITEMS = { quick_picks: 9, tall_cards: 12, list_rows: 12, bac_papers: 12, seasonal: 12 };
const DEFAULT_MAX_ITEMS = 10;
const ITEM_KINDS = ['level', 'question', 'cards', 'lesson', 'review', 'paper', 'bot', 'nb', 'challenge', 'daily5', 'other'];

/// Only the app's own screens: "/daily5", "/reels?module=3002" ... never a web address.
export const appRoute = (r) =>
  typeof r === 'string' && /^\/[A-Za-z0-9/_\-?=&,.%:]*$/.test(r) && !r.startsWith('//') && r.length <= 200 ? r : null;

const text = (v) => {
  if (typeof v === 'string') return v.slice(0, 140);
  if (!v || typeof v !== 'object') return null;
  const out = {};
  for (const l of LANGS) if (typeof v[l] === 'string') out[l] = v[l].slice(0, 140);
  return Object.keys(out).length ? out : null;
};

/// A v2 item kept only with a title; unknown keys dropped (no names of people, no school, no wilaya travel here).
function v2Item(it) {
  if (!it || typeof it !== 'object') return null;
  const title = text(it.title);
  if (!title || !it.id) return null;
  const out = { id: String(it.id).slice(0, 80), title };
  const sub = text(it.subtitle);
  if (sub) out.subtitle = sub;
  if (typeof it.subject === 'string') out.subject = it.subject;
  if (typeof it.chapter === 'string') out.chapter = it.chapter.slice(0, 60);
  const route = appRoute(it.route);
  if (route) out.route = route;
  if (ITEM_KINDS.includes(it.kind)) out.kind = it.kind;
  if (Number.isInteger(it.minutes) && it.minutes > 0 && it.minutes <= 120) out.minutes = it.minutes;
  if (typeof it.progress === 'number' && it.progress >= 0 && it.progress <= 1) out.progress = it.progress;
  if (it.report && typeof it.report === 'object' && ['question', 'card', 'set', 'lesson'].includes(it.report.type)) {
    out.report = { type: it.report.type, id: String(it.report.id) };
  }
  return realCounts(out);
}

/// Rank hint for the app's ranker: a slot (0 = first) and/or a weight (-1..1). Anything else dropped.
function rankHint(r) {
  if (!r || typeof r !== 'object') return null;
  const out = {};
  if (Number.isInteger(r.position) && r.position >= 0 && r.position <= 30) out.position = r.position;
  if (typeof r.weight === 'number' && r.weight >= -1 && r.weight <= 1) out.weight = r.weight;
  return Object.keys(out).length ? out : null;
}

/// A v2 shelf from the founder's config, cleaned: known type, app routes only, items capped, counts honest.
/// Shelves that must show real content and have no items are dropped (the app hides empty shelves too).
export function v2Shelf(s) {
  if (!s || !V2_TYPES.includes(s.type)) return null;
  const out = { id: String(s.id || s.type).slice(0, 60), type: s.type };
  const title = text(s.title);
  if (title) out.title = title;
  const kicker = text(s.kicker);
  if (kicker) out.kicker = kicker;
  const seeAll = appRoute(s.see_all);
  if (seeAll) out.see_all = seeAll;
  const rank = rankHint(s.rank);
  if (rank) out.rank = rank;
  if (typeof s.subject === 'string') out.subject = s.subject;
  if (s.data && typeof s.data === 'object') out.data = realCounts(s.data);
  const max = MAX_ITEMS[s.type] || DEFAULT_MAX_ITEMS;
  out.items = (Array.isArray(s.items) ? s.items : []).map(v2Item).filter(Boolean).slice(0, max);
  // hero / event / progress / friends_league / your_channels: the app fills them; others need items
  const appFilled = ['hero', 'event', 'progress', 'friends_league', 'your_channels', 'continue'];
  if (!appFilled.includes(s.type) && out.items.length === 0) return null;
  return out;
}

/// Today's plan hint (config today_plan[stream]): the subject (hero tint), chapter (hero art) and title. The app
/// keeps its own live step progress (Daily 5 on the phone); done today comes from the server state.
function heroHint(state, cfg) {
  const plan = cfg.today_plan && typeof cfg.today_plan === 'object' ? cfg.today_plan[state?.stream] : null;
  if (!plan || typeof plan !== 'object') return null;
  const data = { done: !!state?.daily5_today };
  if (typeof plan.subject === 'string') data.subject = plan.subject;
  if (typeof plan.chapter === 'string') data.chapter = plan.chapter.slice(0, 60);
  if (Number.isInteger(plan.minutes) && plan.minutes > 0 && plan.minutes <= 120) data.minutes = plan.minutes;
  const out = { id: 'hero', type: 'hero', data, items: [] };
  const title = text(plan.title);
  if (title) out.title = title;
  return out;
}

/// Pure: state (get_home_state) + config (R2) -> home.json. Tested in test/home.test.mjs.
export function buildHome(state, config, now = Date.now()) {
  const cfg = config && typeof config === 'object' ? config : {};
  const stream = state?.stream ?? null;
  const spotlight = [];
  const shelves = [];
  const firstMatchDone = !!state?.first_match_done;

  if (!firstMatchDone && stream) {
    spotlight.push({
      id: 'first_match', type: 'first_match', priority: 100, action: '/daily5', image: IMG('maths_zellige'),
    });
  }
  if (state?.new_student && cfg.channels_enabled) {
    spotlight.push({
      id: 'join_channels', type: 'join_channels', priority: 90, action: '/channels', image: IMG('general_arches'),
    });
  }

  const bac = state?.bac || {};
  if (bac.confirmed && Number.isInteger(bac.days_left) && stream) {
    spotlight.push({
      id: 'bac_countdown', type: 'bac_countdown', priority: 40, action: '/daily5', image: IMG('hg_mountains'),
      params: { days: bac.days_left },
    });
    shelves.push({ id: 'banner', type: 'banner', data: { kind: 'countdown', days_left: bac.days_left } });
  }

  const streak = state?.streak || {};
  if (Number.isInteger(streak.current) && streak.current >= 3) {
    spotlight.push({
      id: `streak_${streak.current}`, type: 'personal', priority: 60, image: IMG('chemistry_dunes'),
      params: { kind: 'streak', days: streak.current },
    });
  }

  for (const s of Array.isArray(cfg.spotlight) ? cfg.spotlight : []) {
    if (s && s.id && s.type && forStream(s, stream) && inWindow(s, now)) spotlight.push(clean(s));
  }
  const hero = stream ? heroHint(state, cfg) : null;
  if (hero) shelves.push(hero);
  // Bac papers of the student's stream (config bac_papers[stream]: items with route + title)
  const papers = stream && cfg.bac_papers && typeof cfg.bac_papers === 'object' ? cfg.bac_papers[stream] : null;
  if (Array.isArray(papers)) {
    const p = v2Shelf({ id: 'bac_papers', type: 'bac_papers', items: papers.map((x) => ({ kind: 'paper', ...x })) });
    if (p) shelves.push(p);
  }
  for (const s of Array.isArray(cfg.shelves) ? cfg.shelves : []) {
    if (!s || !s.type || !forStream(s, stream) || !inWindow(s, now)) continue;
    if (V2_TYPES.includes(s.type)) {
      const v2 = v2Shelf(s);
      if (v2) shelves.push(v2);
    } else {
      shelves.push(clean(s));
    }
  }

  return {
    v: 1,
    generated_at: new Date(now).toISOString(),
    ttl_s: CACHE_SECONDS,
    theme: typeof cfg.theme === 'string' ? cfg.theme : 'default',
    new_student: !!state?.new_student,
    // Home v2 (app 1.4.1+): v2 shelf types are inside `shelves`; old apps skip them
    shelves_v: 2,
    spotlight: spotlight.slice(0, 8),
    shelves,
  };
}

// ------------------------------------------------------------------ founder broadcast card (Notifications V2)
// kl-push writes v1/notif/active.json (R2, no counts, no user data) from notif_broadcasts_active(). Merged AFTER the
// 15-min per-student cache, so a cancel or an end shows within a minute. Key "broadcast" absent = no card (old apps
// never read it; the new app hides it at ends_at by its own timer, also offline, and when dismissed).

/** The card for this student (stream + request language), or null. Pure (test/home.test.mjs). */
export function broadcastFor(active, stream, lang, now = Date.now()) {
  const list = Array.isArray(active?.broadcasts) ? active.broadcasts : [];
  for (const b of list) {
    if (!b || typeof b.id !== 'string') continue;
    const start = Date.parse(b.starts_at);
    const end = Date.parse(b.ends_at);
    if (!(now >= start && now < end)) continue;
    const a = b.audience || {};
    if (Array.isArray(a.streams) && a.streams.length && !a.streams.includes(stream || 'other')) continue;
    if (Array.isArray(a.langs) && a.langs.length && !a.langs.includes(lang)) continue;
    const pickLang = (o) => (o && typeof o === 'object' ? o[lang] || o.ar || o.fr || o.en : null);
    const body = pickLang(b.body);
    if (typeof body !== 'string' || !body || body.includes('{name}')) continue;
    const title = pickLang(b.title);
    const route = appRoute(b.route);
    return {
      id: b.id.slice(0, 40), ...(typeof title === 'string' && title ? { title: title.slice(0, 50) } : {}),
      body: body.slice(0, 140), ...(route ? { route } : {}),
      starts_at: new Date(start).toISOString(), ends_at: new Date(end).toISOString(), dismissible: true,
    };
  }
  return null;
}

let activeCache = { at: 0, value: null };

async function readActive(env) {
  if (Date.now() - activeCache.at < 60_000) return activeCache.value;
  let value = null;
  try {
    const obj = await env.FILES.get('v1/notif/active.json');
    if (obj) value = JSON.parse(await obj.text());
  } catch {
    value = null; // a broken file never breaks Home: no card
  }
  activeCache = { at: Date.now(), value };
  return value;
}

/** Adds the card when there is one; the body is otherwise unchanged. */
export function withBroadcast(body, active, stream, lang, now = Date.now()) {
  const card = broadcastFor(active, stream, lang, now);
  return card ? { ...body, broadcast: card } : body;
}

// ------------------------------------------------------------------ config (R2), state (Supabase)

let configCache = { at: 0, value: {} };

async function readConfig(env) {
  if (Date.now() - configCache.at < 300_000) return configCache.value;
  let value = {};
  try {
    const obj = await env.FILES.get('v1/home/config.json');
    if (obj) value = JSON.parse(await obj.text());
  } catch {
    value = configCache.value; // a broken file never breaks Home
  }
  configCache = { at: Date.now(), value };
  return value;
}

async function homeState(token, env, fetchImpl) {
  const r = await fetchImpl(`${env.SB_URL}/rest/v1/rpc/get_home_state`, {
    method: 'POST',
    headers: { apikey: env.SB_ANON, authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: '{}',
  });
  if (r.status === 401 || r.status === 403) return { error: 'signed_out' };
  if (!r.ok) return { error: 'server' };
  return { state: await r.json() };
}

export async function handle(request, env, ctx, deps = {}) {
  const fetchImpl = deps.fetch || fetch;
  const cache = deps.cache || caches.default;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.pathname !== '/v1/home') return json({ error: 'not_found' }, 404);
  const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  if (!token) return json({ error: 'signed_out' }, 401);
  const lang = LANGS.includes(url.searchParams.get('lang')) ? url.searchParams.get('lang') : 'ar';

  const uid = await verifiedUser(token, env, Date.now(), fetchImpl, deps.keys || null);
  const key = uid ? new Request(`https://kl-home.cache/v1/home/${uid}/${lang}`) : null;
  const active = () => (deps.readActive || readActive)(env).catch(() => null);
  if (key) {
    const hit = await cache.match(key);
    if (hit) {
      const { _stream, ...cached } = await hit.json();
      return json(withBroadcast(cached, await active(), _stream ?? null, lang), 200, { 'x-cache': 'hit' });
    }
  }
  const r = await homeState(token, env, fetchImpl);
  if (r.error === 'signed_out') return json({ error: 'signed_out' }, 401);
  if (r.error) return json({ error: 'try_later' }, 503);
  const body = buildHome(r.state, await (deps.readConfig || readConfig)(env));
  if (key) {
    // _stream: only for the broadcast filter after the cache; never sent to the phone
    const put = cache.put(key, new Response(JSON.stringify({ ...body, _stream: r.state?.stream ?? null }), {
      headers: { 'content-type': 'application/json', 'cache-control': `max-age=${CACHE_SECONDS}` },
    }));
    if (ctx?.waitUntil) ctx.waitUntil(put); else await put;
  }
  return json(withBroadcast(body, await active(), r.state?.stream ?? null, lang), 200, { 'x-cache': 'miss' });
}

export default {
  // CORS for the website (cors.js): OPTIONS answered, our site can read the answers
  fetch: corsFetch((request, env, ctx) => handle(request, env, ctx)),
};
