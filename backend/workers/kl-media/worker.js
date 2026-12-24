// kl-media: upload and read of the student photos.
//   POST /v1/page/<upload id>   body = [4 bytes: length of the photo][photo.jpg][thumb.jpg]  -> {ok}   (an id works once)
//   POST /v1/read               {"items": [{"k": "note", "id": "...", "p": 1, "s": "t"|"f"}, ...]}  (1 to 10)
//        -> [4 bytes: length of the JSON][JSON: [bytes of item 1, bytes of item 2, ...]][photo 1][photo 2]...  0 = not allowed
//   GET  /health
// Both need the student's login. Who may see what is decided by the database (media_claim / media_read, SQL 204), in one
// call per request. No file key, no link and no student id ever goes back to a phone. Logs: error codes only.
import { userOf } from './auth.js';
import { corsFetch } from './cors.js';
import { serviceHeaders, sbSecret } from './sb_key.js';
import { checkJpeg } from './jpeg.js';
import { okKey, store, thumbKey } from './store.js';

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

async function handle(req, env) {
  const url = new URL(req.url);
  const answer = (status, body, headers = {}) => new Response(body instanceof Uint8Array ? body : JSON.stringify(body), {
    status, headers: { 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff',
      'content-type': body instanceof Uint8Array ? 'application/octet-stream' : 'application/json', ...headers },
  });
  if (url.pathname === '/health') return answer(200, { ok: true, bucket: !!env.MEDIA, key: !!sbSecret(env) });
  const up = /^\/v1\/page\/([0-9a-f-]{36})$/.exec(url.pathname);
  const isUp = req.method === 'POST' && up && UUID.test(up[1]);
  const isRead = req.method === 'POST' && url.pathname === '/v1/read';
  if (!isUp && !isRead) return answer(404, { ok: false, error: 'not_found' });
  if (!env.MEDIA || !sbSecret(env)) return answer(503, { ok: false, error: 'not_ready' });
  try {
    const user = await userOf((req.headers.get('authorization') || '').replace(/^Bearer /i, ''), env);
    if (!user || !UUID.test(user)) return answer(401, { ok: false, error: 'signed_out' });
    const r = isUp ? await upload(req, env, user, up[1]) : await read(req, env, user);
    return answer(r.status, r.bytes || r.body);
  } catch (e) {
    console.error('kl-media', isUp ? 'upload' : 'read', String(e?.message || e).slice(0, 60)); // never a key, never an id
    return answer(502, { ok: false, error: 'failed' });
  }
}

export default {
  fetch: corsFetch(handle),
  async scheduled(_event, env) {
    try { console.log('kl-media deleted', await deleteFiles(env)); } catch (e) { console.error('kl-media delete', String(e?.message || e).slice(0, 60)); }
  },
};
