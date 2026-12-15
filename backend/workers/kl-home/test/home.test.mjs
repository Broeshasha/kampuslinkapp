import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildHome, realCounts, verifiedUser, handle, v2Shelf, appRoute, broadcastFor, withBroadcast } from '../worker.js';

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
  // Notifications V2: the broadcast card is merged AFTER the cache (hit too), the private _stream never leaves
  const active = { broadcasts: [{ id: 'bc_1', title: { fr: 'Info' }, body: { fr: 'Bac blanc ce soir', ar: 'x' },
    starts_at: '2020-01-01T00:00:00Z', ends_at: '2999-01-01T00:00:00Z', audience: { streams: ['se'] } }] };
  const r3 = await (await handle(req(), env, null, { ...deps, readActive: async () => active })).json();
  assert.equal(r3.broadcast.body, 'Bac blanc ce soir');
  assert.equal('_stream' in r3, false);
  const r4 = await (await handle(req(), env, null, { ...deps, readActive: async () => ({ broadcasts: [{ ...active.broadcasts[0], audience: { streams: ['m'] } }] }) })).json();
  assert.equal('broadcast' in r4, false);

  const out = await handle(new Request('https://kl-home.test/v1/home'), env, null, deps);
  assert.equal(out.status, 401);
  const refused = await handle(
    new Request('https://kl-home.test/v1/home', { headers: { authorization: 'Bearer x.y.z' } }), env, null,
    { ...deps, fetch: async () => new Response('{}', { status: 401 }) });
  assert.equal(refused.status, 401);
  assert.equal((await handle(new Request('https://kl-home.test/other'), env, null, deps)).status, 404);
});

// ------------------------------------------------------------- Home v2 shelves (not deployed until founder yes)

test('v2: no config -> no v2 shelf (local rules build the Home); shelves_v = 2', () => {
  const h = buildHome(state(), {}, NOW);
  assert.equal(h.shelves_v, 2);
  assert.equal(h.shelves.length, 0);
});

test('v2: hero hint from today_plan of the stream, done from the server state', () => {
  const cfg = { today_plan: { se: { subject: 'physics', chapter: '3002-ch2', minutes: 12, title: { ar: 'خطة', fr: 'Plan' } } } };
  const h = buildHome(state({ daily5_today: true }), cfg, NOW);
  const hero = h.shelves.find((s) => s.type === 'hero');
  assert.deepEqual(hero.data, { done: true, subject: 'physics', chapter: '3002-ch2', minutes: 12 });
  assert.deepEqual(hero.title, { ar: 'خطة', fr: 'Plan' });
  assert.equal(buildHome(state({ stream: 'm' }), cfg, NOW).shelves.some((s) => s.type === 'hero'), false);
});

test('v2: bac papers of the stream only, items need a title, routes are app routes only', () => {
  const cfg = {
    bac_papers: {
      se: [
        { id: 'p1', title: 'Bac 2025 SVT', route: '/modules/3001' },
        { id: 'p2', title: 'Bac 2024', route: 'https://evil.example/x' },
        { id: 'p3' },
      ],
    },
  };
  const h = buildHome(state(), cfg, NOW);
  const p = h.shelves.find((s) => s.type === 'bac_papers');
  assert.deepEqual(p.items.map((i) => i.id), ['p1', 'p2']);
  assert.equal(p.items[0].route, '/modules/3001');
  assert.equal('route' in p.items[1], false);
  assert.equal(p.items[0].kind, 'paper');
  assert.equal(buildHome(state({ stream: 'm' }), cfg, NOW).shelves.length, 0);
});

test('v2: config shelves cleaned (caps, rank hints, counts, empty shelves dropped); old types unchanged', () => {
  const many = Array.from({ length: 20 }, (_, i) => ({ id: `q${i}`, title: `Q${i}`, kind: 'question', count: 3 }));
  const cfg = {
    shelves: [
      { id: 'fix', type: 'list_rows', title: 'Fix', items: many, rank: { position: 3, weight: 0.4, x: 1 }, see_all: '/review' },
      { id: 'grid', type: 'quick_picks', items: many },
      { id: 'season', type: 'seasonal', title: 'Ramadan', kicker: { ar: 'ك' }, items: [] },
      { id: 'season2', type: 'seasonal', title: 'Winter', kicker: 'k', items: [{ id: 'a', title: 'A', minutes: 5, name: 'Sara' }] },
      { id: 'bad', type: 'list_rows', see_all: '//evil', rank: { position: 99 }, items: [{ id: 'b', title: 'B' }] },
      { id: 'mocks', type: 'mocks' },
    ],
  };
  const h = buildHome(state(), cfg, NOW);
  assert.deepEqual(h.shelves.map((s) => s.id), ['fix', 'grid', 'season2', 'bad', 'mocks']);
  const fix = h.shelves[0];
  assert.equal(fix.items.length, 12);
  assert.deepEqual(fix.rank, { position: 3, weight: 0.4 });
  assert.equal(fix.see_all, '/review');
  assert.equal('count' in fix.items[0], false);
  assert.equal(h.shelves[1].items.length, 9);
  assert.deepEqual(h.shelves[2].items[0], { id: 'a', title: 'A', minutes: 5 }); // unknown keys (a name) never travel
  assert.equal('see_all' in h.shelves[3], false);
  assert.equal('rank' in h.shelves[3], false);
  assert.equal(v2Shelf({ type: 'unknown' }), null);
  assert.equal(appRoute('/reels?module=3002&lessons=1,2'), '/reels?module=3002&lessons=1,2');
  assert.equal(appRoute('javascript:alert(1)'), null);
});

// ------------------------------------------------------------- Notifications V2: founder broadcast card

test('broadcast card: only while active, for the stream + language; no card = key absent (1.4.0 body unchanged)', () => {
  const b = { id: 'bc_42', title: { ar: 'إعلان', fr: 'Annonce', en: 'News' }, body: { ar: 'نص', fr: 'Texte', en: 'Text' },
    route: '/daily5', starts_at: '2026-12-15T16:00:00Z', ends_at: '2026-12-15T20:00:00Z', audience: { streams: ['se', 'm'], langs: null } };
  const active = { v: 1, broadcasts: [b] };
  const c = broadcastFor(active, 'se', 'fr', NOW);
  assert.deepEqual(c, { id: 'bc_42', title: 'Annonce', body: 'Texte', route: '/daily5', starts_at: '2026-12-15T16:00:00.000Z',
    ends_at: '2026-12-15T20:00:00.000Z', dismissible: true });
  assert.equal(broadcastFor(active, 'mtm', 'fr', NOW), null); // other stream
  assert.equal(broadcastFor(active, 'se', 'fr', Date.parse('2026-12-15T20:00:00Z')), null); // gone at end time
  assert.equal(broadcastFor(active, 'se', 'fr', Date.parse('2026-12-15T15:59:00Z')), null); // not started
  assert.equal(broadcastFor({ broadcasts: [{ ...b, audience: { langs: ['ar'] } }] }, 'se', 'fr', NOW), null);
  assert.equal(broadcastFor({ broadcasts: [{ ...b, route: 'https://evil.example' }] }, 'se', 'en', NOW).route, undefined);
  assert.equal(broadcastFor({ broadcasts: [{ ...b, body: { en: 'Hi {name}' } }] }, 'se', 'en', NOW), null);
  assert.equal(broadcastFor(null, 'se', 'en', NOW), null);
  const home = buildHome(state(), {}, NOW);
  assert.deepEqual(withBroadcast(home, null, 'se', 'ar', NOW), home);
  assert.equal(JSON.stringify(withBroadcast(home, { broadcasts: [] }, 'se', 'ar', NOW)), JSON.stringify(home));
});
