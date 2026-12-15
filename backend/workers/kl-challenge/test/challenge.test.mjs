import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ChallengeDO, handle, shuffleFor, newCode, CODE, publicKeyHeaders, modulePaths } from '../worker.js';

class MapStorage {
  constructor() {
    this.m = new Map();
  }
  async get(k) {
    const v = this.m.get(k);
    return v === undefined ? undefined : structuredClone(v);
  }
  async put(k, v) {
    this.m.set(k, structuredClone(v));
  }
  async setAlarm() {}
  async deleteAll() {
    this.m.clear();
  }
}

// a tiny published module on the "CDN": 50 questions, one with a figure (id 111)
const lesson = {
  questions: Array.from({ length: 50 }, (_, i) => ({
    id: 100 + i, correct_index: 0, figure: i === 11 ? { src: 'x.png' } : null, option_figures: null,
    i18n: { ar: { prompt: `سؤال ${i}`, options: ['صح', 'خطأ أ', 'خطأ ب'], explanation: 'لأن' },
            en: { prompt: `Q ${i}`, options: ['right', 'wrong a', 'wrong b'], explanation: 'because' } },
  })),
};
const cdn = { 'v1/m/3002/manifest.json': { lessons: [{ id: 500, path: 'v1/b/lesson500.json' }] }, 'v1/b/lesson500.json': lesson };

function world() {
  const reads = [];
  const objects = new Map();
  const users = { 'tok-a': ['uid-a', 'swift_comet42'], 'tok-b': ['uid-b', 'calm_prism07'], 'tok-x': ['uid-x', null] };
  return {
    code: 'ABCD23',
    reads,
    cdnJson: async (p) => { reads.push(p); return cdn[p] || null; },
    stub: (code) => {
      if (!objects.has(code)) objects.set(code, new ChallengeDO({ storage: new MapStorage() }));
      const o = objects.get(code);
      return { fetch: (_u, init) => o.fetch(new Request('https://do/', init)) };
    },
    fetch: async (url, init) => {
      const t = (init?.headers?.authorization || '').replace('Bearer ', '');
      if (String(url).endsWith('/auth/v1/user')) {
        return users[t] ? new Response(JSON.stringify({ id: users[t][0] })) : new Response('{}', { status: 401 });
      }
      if (String(url).endsWith('/rpc/get_me')) return new Response(JSON.stringify({ username: users[t]?.[1] ?? null }));
      if (String(url).endsWith('/rpc/daily5_sources')) {
        return new Response(JSON.stringify({ streams: { se: [{ module_id: 3002, subject: 'phys', cdn_path: 'v1/m/3002/manifest.json' }] } }));
      }
      return new Response('{}', { status: 404 });
    },
  };
}
const env = { SB_URL: 'https://sb.test', SB_ANON: 'anon', SALT: 's' };
const req = (method, path, token, body) =>
  new Request(`https://w${path}`, { method, headers: token ? { authorization: `Bearer ${token}` } : {},
    ...(body ? { body: JSON.stringify(body) } : {}) });
const items = (n, from = 100) => Array.from({ length: n }, (_, i) => ({ module_id: 3002, lesson_id: 500, question_id: from + i }));

test('codes: 6 readable characters', () => {
  for (let i = 0; i < 50; i++) assert.match(newCode(), CODE);
});

test('create: questions read from the CDN (never sent by the app), shuffled the same for everyone', async () => {
  const w = world();
  const r = await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'beat_me', subject: 'physics', chapter: 2,
    items: items(5), score: 4, seconds: 70 }), env, w);
  assert.equal(r.status, 200);
  const b = await r.json();
  assert.equal(b.code, 'ABCD23');
  assert.equal(b.url, 'https://kampus-link.com/c/ABCD23');
  const q = b.challenge.questions[0];
  assert.equal(q.ar.options[q.correct], 'صح');
  assert.equal(q.en.options[q.correct], 'right');
  assert.deepEqual(b.challenge.creator, { name: 'swift_comet42', score: 4 });
  assert.deepEqual(shuffleFor('ABCD23', [{ ar: { options: [1, 2, 3] }, correct: 0 }]),
    shuffleFor('ABCD23', [{ ar: { options: [1, 2, 3] }, correct: 0 }]));
});

test('create refuses: free text, wrong size, a figure question, no username, unknown title, signed out', async () => {
  const w = world();
  const bad = async (body, token = 'tok-a') => (await handle(req('POST', '/v1/challenges', token, body), env, w)).status;
  const ok = { title: 'beat_me', subject: 'physics', items: items(5), score: 3 };
  assert.equal(await bad({ ...ok, items: [{ prompt: 'my own question?' }, ...items(4)] }), 400);
  assert.equal(await bad({ ...ok, items: items(4) }), 400);
  assert.equal(await bad({ ...ok, items: items(41, 112) }), 400); // above 40
  assert.equal(await bad({ ...ok, items: items(5, 107) }), 422); // includes question 111 (figure)
  assert.equal(await bad({ ...ok, title: 'my custom title' }), 400);
  assert.equal(await bad({ ...ok, score: 9 }), 400);
  assert.equal(await bad(ok, 'tok-x'), 403); // no username yet
  assert.equal(await bad(ok, 'nobody'), 401);
});

test('a friend plays: one result each, side by side; preview has no questions', async () => {
  const w = world();
  await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'quick_five', subject: 'physics', items: items(5), score: 4 }), env, w);
  const g = await (await handle(req('GET', '/v1/challenges/ABCD23', 'tok-b'), env, w)).json();
  assert.equal(g.questions.length, 5);
  let s = await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 5, seconds: 60 }), env, w);
  assert.equal(s.status, 200);
  await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 0 }), env, w); // second try ignored
  const v = await (await handle(req('GET', '/v1/challenges/ABCD23', 'tok-b'), env, w)).json();
  assert.deepEqual(v.results.map((r) => [r.name, r.score, r.me]), [['swift_comet42', 4, false], ['calm_prism07', 5, true]]);
  const p = await handle(req('GET', '/v1/challenges/ABCD23/preview'), env, w);
  const pv = await p.json();
  assert.equal(p.status, 200);
  assert.equal(p.headers.get('access-control-allow-origin'), '*');
  assert.equal('questions' in pv, false);
  assert.equal(pv.size, 5);
  assert.equal((await handle(req('GET', '/v1/challenges/ZZZZZZ/preview'), env, w)).status, 404);
  assert.equal((await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 6 }), env, w)).status, 400);
});

test('create: 20 / 30 / 40 questions accepted (founder 9 Dec), each CDN file read once', async () => {
  // ids 100..149 without 111 (the figure question)
  const ids = Array.from({ length: 50 }, (_, i) => 100 + i).filter((id) => id !== 111);
  for (const n of [20, 30, 40]) {
    const w = world();
    const its = ids.slice(0, n).map((question_id) => ({ module_id: 3002, lesson_id: 500, question_id }));
    const r = await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'beat_me', subject: 'general', items: its, score: 1 }), env, w);
    assert.equal(r.status, 200, `n=${n}`);
    assert.equal((await r.json()).challenge.questions.length, n);
    assert.equal(w.reads.filter((p) => p === 'v1/b/lesson500.json').length, 1);
  }
});

test('create: new subject names (arabic, french, islamic, tamazight, mixed) accepted', async () => {
  for (const subject of ['arabic', 'french', 'islamic', 'tamazight', 'mixed']) {
    const r = await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'beat_me', subject, items: items(5), score: 2 }), env, world());
    assert.equal(r.status, 200, subject);
  }
});

test('key migration: public key in apikey only when sb_publishable_, also Bearer when a legacy JWT', async () => {
  assert.deepEqual(publicKeyHeaders('sb_publishable_FAKE'), { apikey: 'sb_publishable_FAKE', 'content-type': 'application/json' });
  assert.equal(publicKeyHeaders('eyJFAKE.FAKE.FAKE').authorization, 'Bearer eyJFAKE.FAKE.FAKE');
  // modulePaths (rpc daily5_sources) uses it: what the fetch receives, for both kinds
  for (const [key, bearer] of [['sb_publishable_FAKE', false], ['eyJFAKE.FAKE.FAKE', true]]) {
    const seen = [];
    const w = world();
    const f = async (url, init) => { seen.push(init.headers); return w.fetch(url, init); };
    const mods = await modulePaths({ ...env, SB_ANON: key }, f, { fresh: true });
    assert.equal(mods[3002].path, 'v1/m/3002/manifest.json');
    assert.equal(seen[0].apikey, key);
    assert.equal('authorization' in seen[0], bearer);
  }
});

test('Notifications V2: a friend finishing tells kl-push once (usernames + scores only); creator / replay / no binding = nothing', async () => {
  const w = world();
  const events = [];
  const waits = [];
  const envP = { ...env, PUSH: { challengeFinished: async (e) => { events.push(e); return { ok: true }; } } };
  const deps = { ...w, waitUntil: (p) => waits.push(p) };
  await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'quick_five', subject: 'physics', items: items(5), score: 4 }), envP, deps);
  await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-a', { score: 5 }), envP, deps); // the creator again
  const r = await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 3, seconds: 50 }), envP, deps);
  await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 5 }), envP, deps); // second try ignored
  await Promise.all(waits);
  assert.equal(r.status, 200);
  assert.equal(events.length, 1);
  const { at, ...e } = events[0];
  assert.deepEqual(e, { creator: 'uid-a', code: 'ABCD23', friend: 'calm_prism07', their: 3, mine: 4, n: 5 });
  assert.ok(Number.isFinite(Date.parse(at)));
  // the creator's account id never travels to a player
  const v = await (await handle(req('GET', '/v1/challenges/ABCD23', 'tok-b'), envP, deps)).text();
  assert.equal(v.includes('uid-a'), false);
  // a push failure never changes the answer; no binding = no call (old deploys / tests)
  const w2 = world();
  const envBad = { ...env, PUSH: { challengeFinished: async () => { throw new Error('down'); } } };
  await handle(req('POST', '/v1/challenges', 'tok-a', { title: 'quick_five', subject: 'physics', items: items(5), score: 4 }), envBad, w2);
  assert.equal((await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 2 }), envBad, w2)).status, 200);
  assert.equal((await handle(req('POST', '/v1/challenges/ABCD23/score', 'tok-b', { score: 2 }), env, world())).status, 404);
});

test('privacy: the creator account id (kept for result pushes) never appears in an answer', async () => {
  const { view } = await import('../worker.js');
  const c = {
    code: 'ABC123', title: 't', subject: 'svt', chapter: 'c1', questions: [{}, {}],
    expires_at: new Date(Date.now() + 1e6).toISOString(), creator_uid: 'uid-secret-1',
    results: [{ player: 'h1', name: 'swift_comet42', score: 7, seconds: 30 }],
  };
  assert.ok(!JSON.stringify(view(c, 'h2', true)).includes('uid-secret-1'));
});
