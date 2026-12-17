import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker, { handle, anonId, objectKey, parseBody, cleanEvent, RateLimiter, MAX_BYTES, MAX_LINES } from '../worker.js';

// ---- a real ES256 key pair, like Supabase's (public key = the JWKS the Worker reads)
const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const jwk = { ...(await crypto.subtle.exportKey('jwk', pair.publicKey)), kid: 'k1', alg: 'ES256' };
const b64u = (bytes) => Buffer.from(bytes).toString('base64url');
async function token(payload, kid = 'k1') {
  const h = b64u(new TextEncoder().encode(JSON.stringify({ alg: 'ES256', kid, typ: 'JWT' })));
  const p = b64u(new TextEncoder().encode(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, pair.privateKey, new TextEncoder().encode(`${h}.${p}`));
  return `${h}.${p}.${b64u(new Uint8Array(sig))}`;
}
const UID = '7f1c2a90-1234-4abc-9def-0123456789ab';
const NOW = Date.parse('2026-12-17T10:20:30.000Z');
const good = await token({ sub: UID, role: 'authenticated', exp: Math.floor(NOW / 1000) + 3600 * 24 * 365 * 5 });

class FakeR2 {
  constructor() { this.objects = new Map(); }
  async put(k, v, opts) { this.objects.set(k, { v, opts }); }
}
const noNetwork = async () => { throw new Error('no network in tests'); };
function setup(extra = {}) {
  const env = { SB_URL: 'https://sb.test', SB_ANON: 'anon', BRAIN_ID_KEY: 'test-key-not-real', BRAIN: new FakeR2(), ...extra };
  const deps = { keys: [jwk], fetch: noNetwork, now: () => NOW, limiter: new RateLimiter(), rand: () => 'abc123' };
  return { env, deps };
}
const ev = (o = {}) => ({ kind: 'answer', item: 'q123', module_id: 3003, time_ms: 8400, correct: true, source: 'plan',
  at: '2026-12-17T09:00:00.000Z', tz: 60, ...o });
const nd = (...rows) => rows.map((r) => (typeof r === 'string' ? r : JSON.stringify(r))).join('\n');
const post = (body, tok = good, headers = {}) => new Request('https://w/v1/events', {
  method: 'POST', body, headers: { ...(tok ? { authorization: `Bearer ${tok}` } : {}), 'content-type': 'application/x-ndjson', ...headers },
});

// ---- auth
test('no token: 401', async () => {
  const { env, deps } = setup();
  assert.equal((await handle(post(nd(ev()), null), env, deps)).status, 401);
  assert.equal(env.BRAIN.objects.size, 0);
});

test('bad tokens: 401 (garbage, wrong signature, expired, wrong role, unknown key); nothing stored', async () => {
  const { env, deps } = setup();
  const other = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const forged = good.split('.').slice(0, 2).join('.') + '.' +
    b64u(new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, other.privateKey, new TextEncoder().encode('x'))));
  const bad = [
    'garbage',
    forged,
    await token({ sub: UID, role: 'authenticated', exp: Math.floor(Date.now() / 1000) - 10 }),
    await token({ sub: UID, role: 'anon', exp: Math.floor(Date.now() / 1000) + 3600 }),
    await token({ sub: UID, role: 'authenticated', exp: Math.floor(Date.now() / 1000) + 3600 }, 'unknown-kid'),
  ];
  for (const t of bad) assert.equal((await handle(post(nd(ev()), t), env, deps)).status, 401, t.slice(0, 20));
  assert.equal(env.BRAIN.objects.size, 0);
});

test('older-format token: checked by Supabase auth (only call), 401 when Supabase says no', async () => {
  const { env, deps } = setup();
  const calls = [];
  deps.fetch = async (url, init) => {
    calls.push(String(url));
    const ok = init.headers.authorization === 'Bearer hs256.ok.sig';
    return ok ? new Response(JSON.stringify({ id: UID })) : new Response('{}', { status: 401 });
  };
  assert.equal((await handle(post(nd(ev()), 'hs256.ok.sig'), env, deps)).status, 200);
  assert.equal((await handle(post(nd(ev()), 'hs256.no.sig'), env, deps)).status, 401);
  assert.deepEqual(calls, ['https://sb.test/auth/v1/user', 'https://sb.test/auth/v1/user']);
});

test('ES256 token: verified locally, no Supabase call at all', async () => {
  const { env, deps } = setup();
  const r = await handle(post(nd(ev())), env, deps); // deps.fetch throws if called
  assert.equal(r.status, 200);
});

test('no BRAIN_ID_KEY secret: 503 and nothing stored (never a plain user id)', async () => {
  const { env, deps } = setup({ BRAIN_ID_KEY: undefined });
  assert.equal((await handle(post(nd(ev())), env, deps)).status, 503);
  assert.equal(env.BRAIN.objects.size, 0);
});

// ---- body
test('body over 256 KB: 413 (declared or streamed)', async () => {
  const { env, deps } = setup();
  const big = 'x'.repeat(MAX_BYTES + 1);
  assert.equal((await handle(post(big), env, deps)).status, 413);
  const stream = new ReadableStream({ start(c) { c.enqueue(new TextEncoder().encode(big)); c.close(); } });
  const r = new Request('https://w/v1/events', { method: 'POST', body: stream, duplex: 'half', headers: { authorization: `Bearer ${good}` } });
  assert.equal((await handle(r, env, deps)).status, 413);
  assert.equal(env.BRAIN.objects.size, 0);
});

test('more than 500 lines: 413; exactly 500: accepted', async () => {
  const { env, deps } = setup();
  const line = JSON.stringify(ev());
  assert.equal((await handle(post(Array(MAX_LINES + 1).fill(line).join('\n')), env, deps)).status, 413);
  const r = await handle(post(Array(MAX_LINES).fill(line).join('\n')), env, deps);
  assert.deepEqual(await r.json(), { ok: true, accepted: 500, skipped: 0 });
});

test('bad lines are skipped and counted, good lines kept', async () => {
  const { env, deps } = setup();
  const body = nd(
    ev(),
    '{not json',
    ev({ kind: 'chat' }),
    ev({ source: 'ads' }),
    ev({ item: '' }),
    ev({ module_id: 'abc' }),
    ev({ at: 'yesterday-ish' }),
    ev({ at: '2025-01-01T00:00:00Z' }), // too old
    ev({ time_ms: 'slow' }),
    '[1,2,3]',
    '',
    ev({ kind: 'review', source: 'daily5' }),
  );
  const r = await handle(post(body), env, deps);
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { ok: true, accepted: 2, skipped: 9 });
  const [obj] = [...env.BRAIN.objects.values()];
  assert.equal(obj.v.trim().split('\n').length, 2);
  assert.equal(obj.opts.httpMetadata.contentType, 'application/x-ndjson');
});

test('only bad lines: ok, nothing written', async () => {
  const { env, deps } = setup();
  assert.deepEqual(await (await handle(post(nd(ev({ kind: 'x' }))), env, deps)).json(), { ok: true, accepted: 0, skipped: 1 });
  assert.equal(env.BRAIN.objects.size, 0);
});

test('clean: unknown fields dropped, numbers clamped, strings capped', () => {
  const e = cleanEvent(ev({
    user_id: UID, email: 'a@b.c', name: 'X', school: 'Y', wilaya: 16, extra: { a: 1 },
    time_ms: 9_999_999, difficulty: 99, tz: 5000, item: 'i'.repeat(500), ref: 'r'.repeat(500), skill_id: 's'.repeat(500),
    hint_used: 'yes', offline: false,
  }), NOW);
  assert.deepEqual(Object.keys(e).sort(), ['at', 'correct', 'difficulty', 'item', 'kind', 'module_id', 'offline', 'ref', 'skill_id', 'source', 'time_ms', 'tz']);
  assert.equal(e.time_ms, 600000);
  assert.equal(e.difficulty, 10);
  assert.equal(e.tz, 840);
  assert.equal(e.item.length, 64);
  assert.equal(e.ref.length, 128);
  assert.equal(e.skill_id.length, 32);
  assert.equal(cleanEvent(ev({ time_ms: -5 }), NOW).time_ms, 0);
  assert.equal(cleanEvent(ev({ time_ms: undefined }), NOW).time_ms, 0);
  assert.equal(cleanEvent(ev({ at: NOW - 1000 }), NOW).at, new Date(NOW - 1000).toISOString());
  for (const k of ['answer', 'review', 'view', 'hint', 'video']) assert.ok(cleanEvent(ev({ kind: k }), NOW), k);
  for (const s of ['plan', 'daily5', 'reels', 'game', 'night_battle', 'challenge', 'free']) assert.ok(cleanEvent(ev({ source: s }), NOW), s);
});

test('parseBody handles CRLF lines', () => {
  assert.deepEqual(parseBody(`${JSON.stringify(ev())}\r\n${JSON.stringify(ev())}\r\n`, NOW).accepted, 2);
});

// ---- anonymous id + R2 key
test('anon id: stable, 32 hex, keyed, contains no user id', async () => {
  const a = await anonId(UID, 'key-1');
  assert.match(a, /^[0-9a-f]{32}$/);
  assert.equal(await anonId(UID, 'key-1'), a);
  assert.equal(await anonId(UID, 'key-1\r\n'), a, 'a piped secret with a trailing newline gives the same id');
  assert.notEqual(await anonId(UID, 'key-2'), a);
  assert.notEqual(await anonId('another-user', 'key-1'), a);
  assert.ok(!a.includes(UID.replace(/-/g, '').slice(0, 8)));
});

test('stored file: right key format, no user id / email anywhere', async () => {
  const { env, deps } = setup();
  await handle(post(nd(ev({ user_id: UID, email: 'kid@example.com' }))), env, deps);
  const [[key, obj]] = [...env.BRAIN.objects.entries()];
  const anon = await anonId(UID, env.BRAIN_ID_KEY);
  assert.equal(key, `brain/events/2026-12-17/${anon}/${NOW}-abc123.ndjson`);
  assert.match(key, /^brain\/events\/\d{4}-\d{2}-\d{2}\/[0-9a-f]{32}\/\d+-[0-9a-z]+\.ndjson$/);
  for (const s of [key, obj.v]) {
    assert.ok(!s.includes(UID), 'no user id');
    assert.ok(!s.includes('kid@example.com'), 'no email');
  }
  assert.equal(objectKey('a'.repeat(32), Date.parse('2026-01-02T23:59:59Z'), 'r'), `brain/events/2026-01-02/${'a'.repeat(32)}/${Date.parse('2026-01-02T23:59:59Z')}-r.ndjson`);
});

test('two requests in the same millisecond do not overwrite each other (random part)', async () => {
  const { env, deps } = setup();
  delete deps.rand;
  await handle(post(nd(ev())), env, deps);
  await handle(post(nd(ev())), env, deps);
  assert.equal(env.BRAIN.objects.size, 2);
});

// ---- rate limit
test('rate limit: 60 per anon id per hour, then 429; next hour allowed again', async () => {
  const { env, deps } = setup();
  for (let i = 0; i < 60; i++) assert.equal((await handle(post(nd(ev())), env, deps)).status, 200, `req ${i}`);
  const r = await handle(post(nd(ev())), env, deps);
  assert.equal(r.status, 429);
  assert.equal(r.headers.get('retry-after'), '3600');
  const later = NOW + 3_600_000;
  deps.now = () => later;
  assert.equal((await handle(post(nd(ev({ at: later - 1000 }))), env, deps)).status, 200);
});

test('rate limit is per student; memory is bounded', () => {
  const rl = new RateLimiter(2, 3);
  assert.ok(rl.hit('a', 0) && rl.hit('a', 0));
  assert.equal(rl.hit('a', 0), false);
  assert.ok(rl.hit('b', 0));
  for (const k of ['c', 'd', 'e', 'f']) rl.hit(k, 0);
  assert.ok(rl.m.size <= 3);
});

// ---- routes + CORS
test('routes: /health, 404, 405', async () => {
  const { env, deps } = setup();
  const h = await handle(new Request('https://w/health'), env, deps);
  assert.deepEqual(await h.json(), { ok: true });
  assert.equal((await handle(new Request('https://w/nope'), env, deps)).status, 404);
  assert.equal((await handle(new Request('https://w/v1/events'), env, deps)).status, 405);
  assert.equal((await handle(new Request('https://w/v1/events', { method: 'PUT', body: 'x' }), env, deps)).status, 405);
  assert.equal((await handle(new Request('https://w/health', { method: 'POST' }), env, deps)).status, 405);
});

test('CORS through the default export: preflight from the website, header on answers, none for other sites', async () => {
  const env = setup().env;
  const pre = await worker.fetch(new Request('https://w/v1/events', { method: 'OPTIONS', headers: { origin: 'https://kampus-link.com' } }), env);
  assert.equal(pre.status, 204);
  assert.match(pre.headers.get('access-control-allow-methods'), /POST/);
  assert.match(pre.headers.get('access-control-allow-headers'), /authorization/);
  const h = await worker.fetch(new Request('https://w/health', { headers: { origin: 'https://kampus-link.com' } }), env);
  assert.equal(h.headers.get('access-control-allow-origin'), 'https://kampus-link.com');
  const e = await worker.fetch(new Request('https://w/health', { headers: { origin: 'https://evil.example' } }), env);
  assert.equal(e.headers.get('access-control-allow-origin'), null);
  assert.equal((await worker.fetch(new Request('https://w/v1/events', { method: 'OPTIONS', headers: { origin: 'https://evil.example' } }), env)).status, 403);
});
