// kl-media: who may read and write, one upload per id, clean photos only, nothing leaks. Fake Supabase + fake bucket.
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import worker, { pack, thumbKey, deleteFiles, MAX_PHOTO } from '../worker.js';
import { readFileSync, readdirSync } from 'node:fs';
import { checkJpeg } from '../jpeg.js';
import { okKey, store } from '../store.js';

const ME = '11111111-1111-4111-8111-111111111111';
const PAGE = '22222222-2222-4222-8222-222222222222';
const NOTE = '33333333-3333-4333-8333-333333333333';
const KEY = `social/notes/${ME}/44444444-4444-4444-8444-444444444444.jpg`;

/** a tiny JPEG shell: SOI, optional segment, SOF0 with the size, SOS, filler, EOI */
export function jpeg(w, h, { seg = null, n = 300 } = {}) {
  const sof = [0xff, 0xc0, 0, 11, 8, h >> 8, h & 255, w >> 8, w & 255, 1, 1, 0x11, 0];
  const s = seg ? [0xff, seg, 0, 6, 1, 2, 3, 4] : [];
  return Uint8Array.from([0xff, 0xd8, 0xff, 0xe0, 0, 4, 74, 70, ...s, ...sof, 0xff, 0xda, 0, 2, ...new Array(n).fill(7), 0xff, 0xd9]);
}
const body = (photo, thumb) => { const o = new Uint8Array(4 + photo.length + thumb.length); new DataView(o.buffer).setUint32(0, photo.length); o.set(photo, 4); o.set(thumb, 4 + photo.length); return o; };

let files, calls, answers;
const env = { SB_URL: 'https://sb.test', SUPABASE_SECRET_KEY: 'sb_secret_test', AI: { run: async () => { throw new Error('not here'); } },
  MEDIA: { put: async (k, v) => { files.set(k, new Uint8Array(v)); }, get: async (k) => (files.has(k) ? { arrayBuffer: async () => files.get(k).slice().buffer } : null),
    delete: async (ks) => { for (const k of ks) files.delete(k); } } };
beforeEach(() => {
  files = new Map(); calls = [];
  answers = { media_claim: { ok: true, key: KEY }, media_stored: { ok: true }, media_read: [KEY], media_delete_due: { on: false, files: [] }, media_deleted: 1 };
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/auth/v1/user')) return init.headers.authorization === 'Bearer good' ? Response.json({ id: ME }) : new Response('{}', { status: 401 });
    const name = u.split('/').pop();
    calls.push([name, JSON.parse(init.body)]);
    const a = answers[name];
    return a instanceof Error ? new Response('secret detail', { status: 500 }) : Response.json(typeof a === 'function' ? a(calls.length) : a);
  };
});
const call = (path, { method = 'POST', token = 'good', data } = {}) => worker.fetch(new Request(`https://m.test${path}`, { method, headers: token ? { authorization: `Bearer ${token}` } : {}, body: data }), env);
const readReq = (items, token) => call('/v1/read', { token, data: JSON.stringify({ items }) });
const unpack = async (res) => { const b = new Uint8Array(await res.arrayBuffer()); const n = new DataView(b.buffer).getUint32(0); return { lens: JSON.parse(new TextDecoder().decode(b.slice(4, 4 + n))), rest: b.slice(4 + n) }; };

test('no login = nothing, no database call', async () => {
  assert.equal((await readReq([{ k: 'note', id: NOTE, p: 1, s: 't' }], null)).status, 401);
  assert.equal((await call(`/v1/page/${PAGE}`, { token: 'bad', data: body(jpeg(800, 1100), jpeg(400, 550)) })).status, 401);
  assert.equal(calls.length, 0);
});

test('there is no public address: GET of a photo, a key or a note is 404', async () => {
  files.set(KEY, jpeg(8, 8));
  for (const p of [`/${KEY}`, `/v1/read`, `/v1/page/${PAGE}`, `/notes/${ME}`]) assert.equal((await call(p, { method: 'GET' })).status, 404, p);
});

test('upload: photo + thumbnail stored under the key of the database, the key is not answered', async () => {
  const r = await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(400, 550)) });
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { ok: true });
  assert.deepEqual([...files.keys()].sort(), [KEY, thumbKey(KEY)].sort());
  assert.deepEqual(calls.map((c) => c[0]), ['media_claim', 'media_stored']);
  assert.equal(calls[0][1].p_user, ME);
  assert.match(calls[0][1].p_sha256, /^[0-9a-f]{64}$/);
});

test('upload refused: wrong or used id, a photo the admin removed; nothing is written', async () => {
  for (const [a, status] of [[{ ok: false, error: 'not_found' }, 409], [{ ok: false, error: 'refused' }, 403], [{ ok: false, error: 'used', same: false }, 409]]) {
    answers.media_claim = a;
    assert.equal((await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(400, 550)) })).status, status);
  }
  assert.equal(files.size, 0);
  answers.media_claim = { ok: false, error: 'used', same: true };          // the first answer got lost
  assert.deepEqual(await (await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(400, 550)) })).json(), { ok: true, again: true });
});

test('upload: GPS / EXIF, comments, too big sides, not a JPEG, too heavy = refused before the database', async () => {
  const good = jpeg(400, 550);
  for (const bad of [jpeg(800, 1100, { seg: 0xe1 }), jpeg(800, 1100, { seg: 0xfe }), jpeg(1281, 900), new Uint8Array(500), jpeg(800, 1100).slice(0, 200)]) {
    assert.equal((await call(`/v1/page/${PAGE}`, { data: body(bad, good) })).status, 400);
  }
  assert.equal((await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(400, 550, { seg: 0xe1 })) })).status, 400);
  assert.equal((await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(700, 900)) })).status, 400);
  assert.equal((await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100, { n: MAX_PHOTO }), good) })).status, 400);
  assert.equal(calls.length, 0);
});

test('read: only what the database allows, in order, sizes 0 for a refusal; one database call', async () => {
  const full = jpeg(800, 1100, { n: 500 }), small = jpeg(400, 550);
  files.set(KEY, full); files.set(thumbKey(KEY), small);
  answers.media_read = [KEY, null, KEY];
  const r = await readReq([{ k: 'note', id: NOTE, p: 1, s: 't' }, { k: 'note', id: NOTE, p: 2, s: 'f' }, { k: 'note', id: NOTE, p: 1, s: 'f' }]);
  assert.match(r.headers.get('cache-control'), /no-store/);
  const { lens, rest } = await unpack(r);
  assert.deepEqual(lens, [small.length, 0, full.length]);
  assert.deepEqual(rest.slice(0, small.length), small);
  assert.deepEqual(rest.slice(small.length), full);
  assert.equal(calls.length, 1);
  assert.equal(calls[0][1].p_user, ME);
});

test('read: bad lists refused; a strange key from anywhere is never read', async () => {
  for (const items of [[], 'x', [{ k: 'user', id: NOTE, p: 1, s: 't' }], [{ k: 'note', id: '../x', p: 1, s: 't' }], new Array(11).fill({ k: 'note', id: NOTE, p: 1, s: 't' })]) {
    assert.equal((await readReq(items)).status, 400);
  }
  files.set('brain/events/x', jpeg(8, 8));
  answers.media_read = ['brain/events/x'];
  assert.deepEqual((await unpack(await readReq([{ k: 'note', id: NOTE, p: 1, s: 'f' }]))).lens, [0]);
});

test('a database problem = 502 without details', async () => {
  answers.media_read = new Error();
  const r = await readReq([{ k: 'note', id: NOTE, p: 1, s: 't' }]);
  assert.equal(r.status, 502);
  assert.deepEqual(await r.json(), { ok: false, error: 'failed' });
});

test('nightly delete: nothing while the switch is off; else both files, then reported', async () => {
  files.set(KEY, jpeg(8, 8)); files.set(thumbKey(KEY), jpeg(8, 8));
  assert.equal(await deleteFiles(env), 0);
  assert.equal(files.size, 2);
  let n = 0;
  answers.media_delete_due = () => (n++ ? { on: true, files: [] } : { on: true, files: [{ id: 9, key: KEY }, { id: 10, key: '../evil' }] });
  assert.equal(await deleteFiles(env), 1);
  assert.equal(files.size, 0);
  assert.deepEqual(calls.find((c) => c[0] === 'media_deleted')[1], { p_ids: [9] });
});

test('CORS: only our site; health says ready without a value', async () => {
  const h = await worker.fetch(new Request('https://m.test/health', { headers: { origin: 'https://evil.example' } }), env);
  assert.deepEqual(await h.json(), { ok: true, bucket: true, key: true, ai: true, round: false });
  assert.equal(h.headers.get('access-control-allow-origin'), null);
  assert.deepEqual([...pack([])].slice(4), [91, 93]);
  assert.equal(checkJpeg(jpeg(1280, 1280)).ok, true);
});

const FOREIGN = ['live/schedule.json', 'live/games/2026-12-24.json', `notes/${ME}/${NOTE}.jpg`, `desk/${ME}/${NOTE}.jpg`, `/social/notes/${ME}/${NOTE}.jpg`,
  `live/social/notes/${ME}/${NOTE}.jpg`, 'social/', 'social/notes/', `social/other/${ME}/${NOTE}.jpg`, `social/notes/../../live/${NOTE}.jpg`,
  `social/notes/${ME}/${NOTE}.json`, `SOCIAL/notes/${ME}/${NOTE}.jpg`, `social/notes/${ME}/${NOTE}.jpg\n`, '', null, undefined, 7];

test('the bucket holds the Night Battle answers too: every key outside social/ is refused for read, write and delete', async () => {
  const touched = [];
  const spy = { MEDIA: { get: async (k) => { touched.push(k); }, put: async (k) => { touched.push(k); }, delete: async (k) => { touched.push(k); } } };
  for (const k of FOREIGN) {
    assert.equal(okKey(k), false, String(k));
    await assert.rejects(store(spy).get(k), /key refused/);
    await assert.rejects(store(spy).put(k, new Uint8Array(1), {}), /key refused/);
    await assert.rejects(store(spy).delete([k]), /key refused/);
    await assert.rejects(store(spy).delete([KEY, k]), /key refused/);       // one wrong key = nothing at all
  }
  assert.deepEqual(touched, []);
  for (const k of [KEY, thumbKey(KEY), KEY.replace('/notes/', '/desk/')]) assert.equal(okKey(k), true);
});

test('through the Worker: a live/ key from the database is not read, not written, not deleted, not reported as deleted', async () => {
  files.set('live/games/x.json', jpeg(8, 8));
  answers.media_read = ['live/games/x.json'];
  assert.deepEqual((await unpack(await readReq([{ k: 'note', id: NOTE, p: 1, s: 'f' }]))).lens, [0]);
  answers.media_claim = { ok: true, key: 'live/games/x.json' };
  assert.equal((await call(`/v1/page/${PAGE}`, { data: body(jpeg(800, 1100), jpeg(400, 550)) })).status, 502);
  answers.media_delete_due = { on: true, files: [{ id: 1, key: 'live/games/x.json' }] };
  assert.equal(await deleteFiles(env), 0);
  assert.deepEqual([...files.keys()], ['live/games/x.json']);
  assert.deepEqual([...files.get('live/games/x.json')], [...jpeg(8, 8)]);
  assert.equal(calls.some((c) => c[0] === 'media_deleted' || c[0] === 'media_stored'), false);
});

test('only store.js touches the bucket', () => {
  const dir = new URL('../', import.meta.url);
  for (const f of readdirSync(dir).filter((x) => x.endsWith('.js') && x !== 'store.js')) {
    assert.doesNotMatch(readFileSync(new URL(f, dir), 'utf8'), /MEDIA\s*(\.|\[)/, f);
  }
  assert.match(readFileSync(new URL('wrangler.toml', dir), 'utf8'), /bucket_name = "kl-live-private"/);
});
