// kl-media: upload and read of the student photos.
//   POST /v1/page/<upload id>   body = [4 bytes: length of the photo][photo.jpg][thumb.jpg]  -> {ok}   (an id works once)
//   POST /v1/read               {"items": [{"k": "note", "id": "...", "p": 1, "s": "t"|"f"}, ...]}  (1 to 10)
//        -> [4 bytes: length of the JSON][JSON: [bytes of item 1, bytes of item 2, ...]][photo 1][photo 2]...  0 = not allowed
//   POST /v1/check/<note or desk id>   the student just posted it: check its photos now -> {ok}. The answer is in the database.
//   GET  /health
// PHOTO CHECK (check.js): a photo that others would see is checked first; the DATABASE keeps it private until every answer is clean.
// No answer (timeout, error, limit of the day) = it waits, and the round every 15 minutes tries again.
// The round is an alarm of the Durable Object Ticker, not a cron: the free account already uses its 5 crons (kl-live/wrangler.toml).
// PRIVATE photos: never sent to the AI while social_check_private is off (SQL 210). On = the round asks about nudity only.
// Both need the student's login. Who may see what is decided by the database (media_claim / media_read, SQL 204), in one
// call per request. No file key, no link and no student id ever goes back to a phone. Logs: error codes only.
import { userOf } from './auth.js';
import { corsFetch } from './cors.js';
import { serviceHeaders, sbSecret } from './sb_key.js';
import { checkJpeg } from './jpeg.js';
import { okKey, store, thumbKey } from './store.js';
import { checkPhoto, isQuota } from './check.js';

export { thumbKey };

export const MAX_PHOTO = 700_000;
export const MAX_THUMB = 90_000;
export const MAX_ITEMS = 10;
const UUID = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/;

async function rpc(env, name, body) {
  const res = await fetch(`${env.SB_URL}/rest/v1/rpc/${name}`, {
    method: 'POST', headers: serviceHeaders(env, { 'content-type': 'application/json' }), body: JSON.stringify(body),
    signal: AbortSignal.timeout(10_000),
  });
  if (!res.ok) throw new Error(`${name} ${res.status}`);
  return res.json();
}

const hex = (buf) => [...new Uint8Array(buf)].map((x) => x.toString(16).padStart(2, '0')).join('');

async function upload(req, env, user, page) {
  const len = Number(req.headers.get('content-length') || 0);
  if (len > MAX_PHOTO + MAX_THUMB + 4) return { status: 413, body: { ok: false, error: 'too_big' } };
  const all = new Uint8Array(await req.arrayBuffer());
  if (all.length > MAX_PHOTO + MAX_THUMB + 4) return { status: 413, body: { ok: false, error: 'too_big' } };
  if (all.length < 8) return { status: 400, body: { ok: false, error: 'bad_input' } };
  const n = new DataView(all.buffer).getUint32(0);
  const photo = all.subarray(4, 4 + n);
  const thumb = all.subarray(4 + n);
  if (n < 1 || n > MAX_PHOTO || photo.length !== n || !thumb.length || thumb.length > MAX_THUMB) return { status: 400, body: { ok: false, error: 'bad_input' } };
  const a = checkJpeg(photo);
  const b = checkJpeg(thumb, 640);
  if (!a.ok || !b.ok) return { status: 400, body: { ok: false, error: 'bad_photo', why: a.ok ? b.why : a.why } };
  const sha = hex(await crypto.subtle.digest('SHA-256', photo));
  const claim = await rpc(env, 'media_claim', { p_user: user, p_page: page, p_sha256: sha, p_bytes: n });
  if (!claim?.ok) {
    // the answer of the first try got lost on the way: the same photo again is fine
    if (claim?.error === 'used' && claim.same === true) return { status: 200, body: { ok: true, again: true } };
    return { status: claim?.error === 'refused' ? 403 : 409, body: { ok: false, error: claim?.error || 'failed' } };
  }
  if (!okKey(claim.key)) throw new Error('bad key');
  const meta = { httpMetadata: { contentType: 'image/jpeg', cacheControl: 'private, no-store' } };
  const files = store(env);
  await Promise.all([files.put(claim.key, photo, meta), files.put(thumbKey(claim.key), thumb, meta)]);
  const done = await rpc(env, 'media_stored', { p_user: user, p_page: page, p_sha256: sha });
  return done?.ok ? { status: 200, body: { ok: true } } : { status: 409, body: { ok: false, error: 'failed' } };
}

/** Photos one after the other in one answer: 10 thumbnails = 1 request (free plan: 100,000 a day for ALL Workers). */
export function pack(parts) {
  const head = new TextEncoder().encode(JSON.stringify(parts.map((p) => (p ? p.byteLength : 0))));
  const out = new Uint8Array(4 + head.length + parts.reduce((s, p) => s + (p ? p.byteLength : 0), 0));
  new DataView(out.buffer).setUint32(0, head.length);
  out.set(head, 4);
  let at = 4 + head.length;
  for (const p of parts) if (p) { out.set(new Uint8Array(p), at); at += p.byteLength; }
  return out;
}

async function read(req, env, user) {
  let items;
  try { items = (await req.json())?.items; } catch { /* below */ }
  if (!Array.isArray(items) || !items.length || items.length > MAX_ITEMS
      || !items.every((i) => i && ['note', 'desk'].includes(i.k) && UUID.test(i.id) && Number.isInteger(i.p) && i.p >= 1 && i.p <= 10 && ['t', 'f'].includes(i.s))) {
    return { status: 400, body: { ok: false, error: 'bad_input' } };
  }
  const keys = await rpc(env, 'media_read', { p_user: user, p_items: items.map(({ k, id, p }) => ({ k, id, p })) });
  const parts = await Promise.all(items.map(async (i, n) => {
    const key = Array.isArray(keys) ? keys[n] : null;
    if (!okKey(key)) return null;
    const o = await store(env).get(i.s === 't' ? thumbKey(key) : key);
    return o ? o.arrayBuffer() : null;
  }));
  return { status: 200, bytes: pack(parts) };
}

/** Nightly: files of deleted notes / accounts. Nothing happens while the database says "on": false. */
export async function deleteFiles(env) {
  let n = 0;
  for (let i = 0; i < 10; i++) {
    const r = await rpc(env, 'media_delete_due', { p_limit: 400 });
    const files = (r?.on === true ? r.files : []).filter((f) => f && Number.isInteger(f.id));
    if (!files.length) break;
    // a key outside social/ is never deleted and never reported as deleted
    const good = files.filter((f) => okKey(f.key));
    if (good.length < files.length) console.error('kl-media delete: keys refused', files.length - good.length);
    if (!good.length) break;
    await store(env).delete(good.flatMap((f) => [f.key, thumbKey(f.key)]));
    await rpc(env, 'media_deleted', { p_ids: good.map((f) => f.id) });
    n += good.length;
  }
  return n;
}

/** Asks the database for waiting photos and answers with the result. only = {user, item}: the item just posted. Returns how many were asked. */
export async function runChecks(env, only = null, rounds = 2) {
  let n = 0;
  for (let i = 0; i < rounds; i++) {
    const c = await rpc(env, 'media_check_claim', { p_user: only?.user ?? null, p_item: only?.item ?? null, p_limit: 5 });
    const files = c?.ok && Array.isArray(c.files) ? c.files : [];
    if (!files.length) break;
    const results = await Promise.all(files.map(async ({ id, key, only }) => {
      const mark = only ? { only } : {};      // a private photo: the database keeps this answer apart from the full check
      try {
        if (!okKey(key)) throw new Error('bad key');
        if (only && only !== 'nudity') throw new Error('unknown check');
        const pics = await Promise.all([store(env).get(key), store(env).get(thumbKey(key))]);
        if (!pics[0] || !pics[1]) throw new Error('no file');
        return { id, ...mark, ...await checkPhoto(env, await Promise.all(pics.map((o) => o.arrayBuffer())), only) };
      } catch (e) {
        console.error('kl-media check', String(e?.message || e).slice(0, 60));
        return { id, ...mark, error: isQuota(e) ? 'quota' : 'failed' };
      }
    }));
    await rpc(env, 'media_check_done', { p_results: results });
    n += files.length;
    if (results.some((r) => r.error === 'quota')) break;
  }
  return n;
}

const TICK = 15 * 60_000;
/** One object, one alarm every 15 minutes: waiting photos; once a night (after 02:40 UTC) the delete list. */
export class Ticker {
  constructor(state, env) { this.s = state.storage; this.env = env; }
  async fetch() {
    if ((await this.s.getAlarm()) === null) await this.s.setAlarm(Date.now() + 60_000);
    return Response.json({ ok: true });
  }
  async alarm() {
    await this.s.setAlarm(Date.now() + TICK);      // first: a crash never stops the round
    try {
      const now = new Date(); const day = now.toISOString().slice(0, 10);
      if (now.getUTCHours() * 60 + now.getUTCMinutes() >= 160 && (await this.s.get('deleted')) !== day) {
        await this.s.put('deleted', day);
        console.log('kl-media deleted', await deleteFiles(this.env));
      } else if (await runChecks(this.env) >= 10) await this.s.setAlarm(Date.now() + 60_000);   // more are waiting
    } catch (e) { console.error('kl-media round', String(e?.message || e).slice(0, 60)); }
  }
}

let armedAt = 0;
async function arm(env, force = false) {
  if (!env.TICKER || (!force && Date.now() - armedAt < 3_600_000)) return !!env.TICKER;
  const r = await env.TICKER.get(env.TICKER.idFromName('round')).fetch('https://ticker/arm');
  armedAt = Date.now();
  return r.ok;
}

async function handle(req, env, ctx) {
  const url = new URL(req.url);
  const answer = (status, body, headers = {}) => new Response(body instanceof Uint8Array ? body : JSON.stringify(body), {
    status, headers: { 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff',
      'content-type': body instanceof Uint8Array ? 'application/octet-stream' : 'application/json', ...headers },
  });
  if (url.pathname === '/health') return answer(200, { ok: true, bucket: !!env.MEDIA, key: !!sbSecret(env), ai: !!env.AI, round: await arm(env, true).catch(() => false) });
  const up = /^\/v1\/page\/([0-9a-f-]{36})$/.exec(url.pathname);
  const isUp = req.method === 'POST' && up && UUID.test(up[1]);
  const isRead = req.method === 'POST' && url.pathname === '/v1/read';
  const chk = /^\/v1\/check\/([0-9a-f-]{36})$/.exec(url.pathname);
  const isCheck = req.method === 'POST' && chk && UUID.test(chk[1]);
  if (!isUp && !isRead && !isCheck) return answer(404, { ok: false, error: 'not_found' });
  if (!env.MEDIA || !sbSecret(env) || !env.AI) return answer(503, { ok: false, error: 'not_ready' });
  try {
    const user = await userOf((req.headers.get('authorization') || '').replace(/^Bearer /i, ''), env);
    if (!user || !UUID.test(user)) return answer(401, { ok: false, error: 'signed_out' });
    ctx?.waitUntil?.(arm(env).catch(() => console.error('kl-media round not started')));
    if (isCheck) { await runChecks(env, { user, item: chk[1] }); return answer(200, { ok: true }); }
    const r = isUp ? await upload(req, env, user, up[1]) : await read(req, env, user);
    return answer(r.status, r.bytes || r.body);
  } catch (e) {
    console.error('kl-media', isUp ? 'upload' : isCheck ? 'check' : 'read', String(e?.message || e).slice(0, 60)); // never a key, never an id
    return answer(502, { ok: false, error: 'failed' });
  }
}

export default {
  fetch: corsFetch(handle),
};
