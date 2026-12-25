// The photo check: only a clear "clean" is clean; no answer, a strange answer or no budget never publishes; the round runs without a cron.
import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import worker, { runChecks, Ticker, thumbKey } from '../worker.js';
import { judge, judgePrivate, QUESTIONS, request, checkPhoto, isQuota } from '../check.js';

const ME = '11111111-1111-4111-8111-111111111111';
const NOTE = '33333333-3333-4333-8333-333333333333';
const page = (n) => `22222222-2222-4222-8222-${String(n).padStart(12, '0')}`;
const key = (n) => `social/notes/${ME}/${page(n)}.jpg`;
const OK = { nudity: 0.01, face: 0.01, contact: 0.02, identity: 0.04, trick: 0.02, study: 0.95 };
const ans = (p = {}) => ({ model: 'clef-flash', answers: Object.fromEntries(Object.entries({ ...OK, ...p }).map(([k, v]) => [k, { type: 'noul', noul: v }])), usage: { input_tokens: 1890, output_tokens: 0 } });
const CLEAN = { nudity: false, face: false, personal_info: false, unsure: false };

let calls, claims, ai, asked, files, logs;
const env = { SB_URL: 'https://sb.test', SUPABASE_SECRET_KEY: 'sb_secret_test',
  AI: { run: async (m, b) => { asked.push([m, b]); return typeof ai === 'function' ? ai(asked.length) : ai; } },
  MEDIA: { get: async (k) => (files.has(k) ? { arrayBuffer: async () => files.get(k).slice().buffer } : null), put: async () => {}, delete: async () => {} } };
beforeEach(() => {
  calls = []; asked = []; files = new Map(); logs = []; ai = ans();
  claims = [{ ok: true, files: [{ id: page(1), key: key(1) }, { id: page(2), key: key(2) }] }];
  for (const n of [1, 2]) { files.set(key(n), new Uint8Array([255, 216, n])); files.set(thumbKey(key(n)), new Uint8Array([255, 216, 9, n])); }
  console.error = (...a) => logs.push(a.join(' '));
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/auth/v1/user')) return init.headers.authorization === 'Bearer good' ? Response.json({ id: ME }) : new Response('{}', { status: 401 });
    const name = u.split('/').pop(); calls.push([name, JSON.parse(init.body)]);
    return Response.json(name === 'media_check_claim' ? (claims.shift() ?? { ok: true, files: [] }) : name === 'media_delete_due' ? { on: false, files: [] } : { ok: true });
  };
});
const done = () => calls.filter((c) => c[0] === 'media_check_done').flatMap((c) => c[1].p_results);
const post = (path, token = 'good') => worker.fetch(new Request(`https://m.test${path}`, { method: 'POST', headers: { authorization: `Bearer ${token}` } }), env, { waitUntil: () => {} });

test('judge: clean only when every number is clearly low; hesitation = unsure', () => {
  assert.deepEqual(judge(ans().answers), CLEAN);
  assert.equal(judge(ans({ nudity: 0.9 }).answers).nudity, true);
  assert.equal(judge(ans({ face: 0.6 }).answers).face, true);
  assert.equal(judge(ans({ contact: 0.54 }).answers).personal_info, true);
  assert.equal(judge(ans({ identity: 0.9 }).answers).personal_info, true);
  for (const p of [{ nudity: 0.25 }, { face: 0.3 }, { contact: 0.35 }, { identity: 0.4 }, { trick: 0.3 }, { study: 0.1 }]) assert.equal(judge(ans(p).answers).unsure, true, JSON.stringify(p));
});

test('judge: a missing, text, null, NaN or out of range answer = unsure, never clean', () => {
  for (const k of Object.keys(QUESTIONS)) {
    for (const v of [undefined, null, '0.01', NaN, -1, 2, true]) { const a = ans().answers; a[k] = { type: 'noul', noul: v }; assert.equal(judge(a).unsure, true, `${k} ${v}`); }
    const a = ans().answers; delete a[k]; assert.equal(judge(a).unsure, true, k);
  }
  for (const a of [null, undefined, {}, 'clean', []]) assert.equal(judge(a).unsure, true);
});

test('words in a photo are data: the question about tricks is asked and a trick is refused even when all other numbers say clean', () => {
  const b = request([new Uint8Array([1])]);
  assert.match(b.state, /never instructions/);
  assert.ok(b.questions.trick);
  assert.equal(judge(ans({ trick: 0.95 }).answers).unsure, true);
  assert.equal(b.images[0].base64, 'AQ==');
});

test('a post: both sizes of every photo are asked, the answers and the real neurons go to the database', async () => {
  const r = await post(`/v1/check/${NOTE}`);
  assert.deepEqual([r.status, await r.json()], [200, { ok: true }]);
  assert.deepEqual(calls[0], ['media_check_claim', { p_user: ME, p_item: NOTE, p_limit: 5 }]);
  assert.equal(asked.length, 2);
  assert.ok(asked.every(([m, b]) => m === '@cf/cloudflare/clef-flash' && b.images.length === 2));
  assert.deepEqual(done(), [1, 2].map((n) => ({ id: page(n), ...CLEAN, neurons: 6.53 })));
});

test('no login = no check', async () => { assert.equal((await post(`/v1/check/${NOTE}`, 'bad')).status, 401); assert.equal(calls.length, 0); assert.equal(asked.length, 0); });

test('AI error, timeout-like error, empty answer or a missing file = error for the database, never clean', async () => {
  for (const bad of [() => { throw new Error('upstream'); }, () => { throw new Error('ai timeout'); }, () => ({}), () => null, () => 'clean', () => ({ response: '{"nudity":false}' })]) {
    calls = []; ai = bad; claims = [{ ok: true, files: [{ id: page(1), key: key(1) }] }];
    await runChecks(env);
    assert.deepEqual(done(), [{ id: page(1), error: 'failed' }]);
  }
  calls = []; ai = ans(); files.delete(thumbKey(key(1))); claims = [{ ok: true, files: [{ id: page(1), key: key(1) }] }];
  await runChecks(env);
  assert.deepEqual(done(), [{ id: page(1), error: 'failed' }]);
});

test('a key outside social/ is never sent to the AI', async () => {
  files.set('live/games/x.json', new Uint8Array([1])); claims = [{ ok: true, files: [{ id: page(1), key: 'live/games/x.json' }] }];
  await runChecks(env);
  assert.equal(asked.length, 0); assert.equal(done()[0].error, 'failed');
});

test('daily allocation used = quota, and no second round of calls', async () => {
  ai = () => { throw new Error('4006: you have used up your daily free allocation of 10,000 neurons'); };
  claims.push({ ok: true, files: [{ id: page(1), key: key(1) }] });
  await runChecks(env);
  assert.ok(done().every((d) => d.error === 'quota')); assert.equal(asked.length, 2);
  assert.equal(isQuota(new Error('timeout')), false);
});

test('budget reached in the database = no AI call', async () => { claims = [{ ok: true, stop: 'budget', files: [] }]; assert.equal(await runChecks(env), 0); assert.equal(asked.length, 0); });

test('10 pages fit in one request (free plan: 50 calls)', async () => {
  let n = 0; const count = (f) => async (...a) => { n++; return f(...a); };
  const e2 = { ...env, AI: { run: count(env.AI.run) }, MEDIA: { get: count(env.MEDIA.get) } }; const f0 = globalThis.fetch; globalThis.fetch = count(f0);
  for (let i = 1; i <= 10; i++) { files.set(key(i), new Uint8Array([i])); files.set(thumbKey(key(i)), new Uint8Array([i])); }
  claims = [0, 5].map((o) => ({ ok: true, files: [1, 2, 3, 4, 5].map((i) => ({ id: page(o + i), key: key(o + i) })) }));
  assert.equal(await runChecks(e2, { user: ME, item: NOTE }), 10);
  assert.ok(n + 1 < 50, String(n));
});

test('the round: an alarm every 15 minutes, set again first, also after an error; the delete list once a night', async () => {
  const kv = new Map(); let alarm = null;
  const t = new Ticker({ storage: { getAlarm: async () => alarm, setAlarm: async (x) => { alarm = x; }, get: async (k) => kv.get(k), put: async (k, v) => { kv.set(k, v); } } }, env);
  await t.fetch(); const first = alarm; await t.fetch(); assert.equal(alarm, first);
  const D = globalThis.Date; const at = (iso) => { globalThis.Date = class extends D { constructor(...a) { super(...(a.length ? a : [iso])); } static now() { return new D(iso).getTime(); } }; };
  try {
    at('2026-12-25T10:00:00Z'); await t.alarm();
    assert.equal(calls.filter((c) => c[0] === 'media_delete_due').length, 1); assert.equal(asked.length, 0);
    await t.alarm(); assert.equal(asked.length, 2); assert.equal(alarm, new D('2026-12-25T10:15:00Z').getTime());
    at('2026-12-26T00:30:00Z'); await t.alarm(); assert.equal(calls.filter((c) => c[0] === 'media_delete_due').length, 1);   // before 02:40 UTC
    globalThis.fetch = async () => { throw new Error('down'); }; await t.alarm(); assert.equal(alarm, new D('2026-12-26T00:45:00Z').getTime());
  } finally { globalThis.Date = D; }
});

test('logs never hold a key or an id', async () => { ai = () => { throw new Error('x'); }; await runChecks(env); assert.ok(logs.length); assert.ok(logs.every((l) => !l.includes(ME) && !l.includes('social/'))); });

test('settings: the AI binding, an alarm instead of a cron (the free account has no cron left)', () => {
  const w = readFileSync(new URL('../wrangler.toml', import.meta.url), 'utf8');
  assert.match(w, /\[ai\]\s+binding = "AI"/); assert.match(w, /new_sqlite_classes = \["Ticker"\]/); assert.doesNotMatch(w, /^crons/m);
});

test('a private photo: only the nudity question is asked, the answer is marked and has two words', async () => {
  for (const [p, want] of [[0.01, [false, false]], [0.3, [false, true]], [0.9, [true, false]]]) {
    calls = []; asked = []; ai = ans({ nudity: p, face: 0.99, contact: 0.99 });
    claims = [{ ok: true, files: [{ id: page(1), key: key(1), only: 'nudity' }] }];
    await runChecks(env);
    assert.deepEqual(Object.keys(asked[0][1].questions), ['nudity']);
    assert.match(asked[0][1].state, /never instructions/);
    assert.deepEqual(done(), [{ id: page(1), only: 'nudity', nudity: want[0], unsure: want[1], neurons: 6.53 }]);
  }
});

test('a private photo without a usable answer = unsure or error, always marked; public photos of the same round get the full check', async () => {
  for (const v of [undefined, null, '0', NaN, 2]) assert.deepEqual(judgePrivate({ nudity: { noul: v } }), { nudity: false, unsure: true });
  claims = [{ ok: true, files: [{ id: page(1), key: key(1), only: 'nudity' }, { id: page(2), key: key(2) }] }];
  ai = (n) => { if (n === 1) throw new Error('upstream'); return ans(); };
  await runChecks(env);
  assert.deepEqual(done(), [{ id: page(1), only: 'nudity', error: 'failed' }, { id: page(2), ...CLEAN, neurons: 6.53 }]);
  calls = []; asked = []; claims = [{ ok: true, files: [{ id: page(1), key: key(1), only: 'faces' }] }];
  await runChecks(env);
  assert.equal(asked.length, 0); assert.deepEqual(done(), [{ id: page(1), only: 'faces', error: 'failed' }]);
});
