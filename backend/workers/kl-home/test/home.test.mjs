import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildHome, realCounts, verifiedUser, handle } from '../worker.js';

const NOW = Date.parse('2026-12-15T17:00:00Z');
const state = (o = {}) => ({
  stream: 'se', new_student: false, first_match_done: true, daily5_today: false,
  streak: { current: 0, today_done: false }, bac: { confirmed: false, days_left: 180 }, lang: 'ar', ...o,
});

test('counts: only real numbers from 10 up, never a small or fake one', () => {
  assert.deepEqual(realCounts({ count: 9, unread: 12, nested: { players_registered: 3, x: 1 }, items: [{ size: 40 }] }),
    { unread: 12, nested: { x: 1 }, items: [{ size: 40 }] });
  assert.deepEqual(realCounts({ count: '50' }), {});
});

test('new student: the first match (no channels slide while channels are off)', () => {
  const h = buildHome(state({ new_student: true, first_match_done: false }), {}, NOW);
  assert.deepEqual(h.spotlight.map((s) => s.type), ['first_match']);
  assert.equal(h.new_student, true);
  const h2 = buildHome(state({ new_student: true, first_match_done: false }), { channels_enabled: true }, NOW);
  assert.deepEqual(h2.spotlight.map((s) => s.type), ['first_match', 'join_channels']);
});

test('bac countdown only with a confirmed date', () => {
  assert.equal(buildHome(state(), {}, NOW).spotlight.some((s) => s.type === 'bac_countdown'), false);
  assert.equal(buildHome(state(), {}, NOW).shelves.length, 0);
  const h = buildHome(state({ bac: { confirmed: true, days_left: 180 } }), {}, NOW);
  assert.equal(h.spotlight.find((s) => s.type === 'bac_countdown').params.days, 180);
  assert.equal(h.shelves[0].data.days_left, 180);
});

test('streak slide from 3 days', () => {
  assert.equal(buildHome(state({ streak: { current: 2 } }), {}, NOW).spotlight.length, 0);
  const s = buildHome(state({ streak: { current: 7 } }), {}, NOW).spotlight[0];
  assert.deepEqual(s.params, { kind: 'streak', days: 7 });
});

test('founder config: stream + time window filters, counts cleaned, streams not sent', () => {
  const cfg = {
    spotlight: [
      { id: 'a', type: 'new_content', streams: ['m'], params: { count: 50 } },
      { id: 'b', type: 'new_content', streams: ['se'], params: { count: 5 } },
      { id: 'c', type: 'new_content', ends_at: '2026-12-01T00:00:00Z' },
      { id: 'd', type: 'new_content', starts_at: '2026-12-20T00:00:00Z' },
      { id: 'e', type: 'live', starts_at: '2026-12-15T17:30:00Z' },
    ],
    shelves: [{ id: 'mocks', type: 'mocks', streams: ['se'] }, { type: 'mine', streams: ['m'] }],
  };
  const h = buildHome(state(), cfg, NOW);
  assert.deepEqual(h.spotlight.map((s) => s.id), ['b', 'e']);
  assert.deepEqual(h.spotlight[0].params, {});
  assert.equal('streams' in h.spotlight[0], false);
  assert.deepEqual(h.shelves.map((s) => s.type), ['mocks']);
  assert.doesNotThrow(() => buildHome(state(), 'broken', NOW));
});

// ------------------------------------------------------------- login token (ES256, like Supabase)

const b64url = (bytes) => Buffer.from(bytes).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

async function keyPair() {
  const kp = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const jwk = { ...(await crypto.subtle.exportKey('jwk', kp.publicKey)), kid: 'k1', alg: 'ES256' };
  return { kp, jwk };
}

async function sign(kp, payload, header = { alg: 'ES256', kid: 'k1', typ: 'JWT' }) {
  const h = b64url(Buffer.from(JSON.stringify(header)));
  const p = b64url(Buffer.from(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, kp.privateKey, new TextEncoder().encode(`${h}.${p}`));
  return `${h}.${p}.${b64url(new Uint8Array(sig))}`;
}

test('login token: valid ES256 -> the student; expired, changed or HS256 -> not trusted', async () => {
  const { kp, jwk } = await keyPair();
  const good = { sub: 'u1', role: 'authenticated', exp: NOW / 1000 + 3600 };
  assert.equal(await verifiedUser(await sign(kp, good), {}, NOW, null, [jwk]), 'u1');
  assert.equal(await verifiedUser(await sign(kp, { ...good, exp: NOW / 1000 - 1 }), {}, NOW, null, [jwk]), null);
  const t = await sign(kp, good);
  const forged = t.split('.');
  forged[1] = b64url(Buffer.from(JSON.stringify({ ...good, sub: 'u2' })));
  assert.equal(await verifiedUser(forged.join('.'), {}, NOW, null, [jwk]), null);
  assert.equal(await verifiedUser(await sign(kp, good, { alg: 'HS256' }), {}, NOW, null, [jwk]), null);
  assert.equal(await verifiedUser(await sign(kp, { ...good, role: 'anon' }), {}, NOW, null, [jwk]), null);
});

// ------------------------------------------------------------- the request: one Supabase call per 15 min

test('request: one Supabase call, then the cache; signed out -> 401', async () => {
  const { kp, jwk } = await keyPair();
  const token = await sign(kp, { sub: 'u1', role: 'authenticated', exp: Date.now() / 1000 + 3600 });
  const store = new Map();
  const cache = {
    match: async (req) => store.get(req.url)?.clone(),
    put: async (req, res) => { store.set(req.url, res); },
  };
  let rpc = 0;
  const deps = {
    keys: [jwk],
    cache,
    readConfig: async () => ({}),
    fetch: async (url) => {
      rpc++;
      assert.match(String(url), /\/rest\/v1\/rpc\/get_home_state$/);
      return new Response(JSON.stringify(state({ streak: { current: 5 } })), { status: 200 });
    },
  };
  const env = { SB_URL: 'https://sb.test', SB_ANON: 'anon' };
  const req = () => new Request('https://kl-home.test/v1/home?lang=fr', { headers: { authorization: `Bearer ${token}` } });
  const r1 = await handle(req(), env, null, deps);
  assert.equal(r1.status, 200);
  assert.equal(r1.headers.get('x-cache'), 'miss');
  assert.equal((await r1.json()).spotlight[0].params.days, 5);
  const r2 = await handle(req(), env, null, deps);
  assert.equal(r2.headers.get('x-cache'), 'hit');
  assert.equal(rpc, 1);

  const out = await handle(new Request('https://kl-home.test/v1/home'), env, null, deps);
  assert.equal(out.status, 401);
  const refused = await handle(
    new Request('https://kl-home.test/v1/home', { headers: { authorization: 'Bearer x.y.z' } }), env, null,
    { ...deps, fetch: async () => new Response('{}', { status: 401 }) });
  assert.equal(refused.status, 401);
  assert.equal((await handle(new Request('https://kl-home.test/other'), env, null, deps)).status, 404);
});
