import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Counter, ChannelDO, handle, POLL_MIN } from '../worker.js';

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
  async list({ prefix }) {
    return new Map([...this.m].filter(([k]) => k.startsWith(prefix)));
  }
}

test('reactions: one per student, switching moves the count, null removes it', async () => {
  const c = new Counter(new MapStorage());
  await c.act('p1', 'u1', 'react', '🔥');
  await c.act('p1', 'u2', 'react', '🔥');
  let r = await c.act('p1', 'u1', 'react', '💡');
  assert.deepEqual(r.post.reactions, { '🔥': 1, '💡': 1 });
  assert.equal(r.post.my_reaction, '💡');
  r = await c.act('p1', 'u1', 'react', null);
  assert.deepEqual(r.post.reactions, { '🔥': 1 });
  assert.equal('my_reaction' in r.post, false);
  assert.equal((await c.act('p1', 'u1', 'react', '💩')).error, 'bad_value');
});

test('poll: one answer per student; counts only after answering and from 5 answers', async () => {
  const c = new Counter(new MapStorage());
  for (let i = 0; i < POLL_MIN - 1; i++) await c.act('q', `u${i}`, 'poll', i % 2);
  let v = (await c.counts(['q'], 'u0')).q;
  assert.equal(v.my_choice, 0);
  assert.equal('poll_counts' in v, false); // 4 answers: no percentages yet
  await c.act('q', 'u9', 'poll', 2);
  v = (await c.counts(['q'], 'u0')).q;
  assert.deepEqual(v.poll_counts, [2, 2, 1]);
  const late = (await c.counts(['q'], 'newcomer')).q;
  assert.equal('poll_counts' in late, false); // not answered: never sees the results
  await c.act('q', 'u0', 'poll', 2); // trying to change the answer: ignored
  assert.deepEqual((await c.counts(['q'], 'u0')).q.poll_counts, [2, 2, 1]);
});

test('preset replies once each; 3 reports hide the post and log it', async () => {
  const s = new MapStorage();
  const c = new Counter(s);
  await c.act('p', 'u1', 'reply', 'got_it');
  await c.act('p', 'u1', 'reply', 'got_it');
  const r = await c.act('p', 'u1', 'reply', 'hard');
  assert.deepEqual(r.post.replies, { got_it: 1, hard: 1 });
  assert.equal((await c.act('p', 'u1', 'reply', 'free text')).error, 'bad_value');
  await c.act('p', 'u1', 'report');
  await c.act('p', 'u1', 'report'); // same student twice: one report
  assert.equal((await c.counts(['p'], 'u1')).p.hidden, false);
  await c.act('p', 'u2', 'report');
  await c.act('p', 'u3', 'report');
  assert.equal((await c.counts(['p'], 'anyone')).p.hidden, true);
  const log = await c.hiddenLog();
  assert.equal(log[0].post, 'p');
  assert.equal(log[0].reports, 3);
});

test('Worker: signed out -> 401; counts + act through one Durable Object per channel', async () => {
  const objects = new Map();
  const deps = {
    stub: (ch) => {
      if (!objects.has(ch)) objects.set(ch, new ChannelDO({ storage: new MapStorage() }));
      const o = objects.get(ch);
      return { fetch: (_u, init) => o.fetch(new Request('https://do/', init)) };
    },
    // a non-ES256 token is checked by Supabase auth: fake it
    fetch: async (url, init) => {
      const t = init.headers.authorization;
      if (!String(url).endsWith('/auth/v1/user') || t !== 'Bearer good') return new Response('{}', { status: 401 });
      return new Response(JSON.stringify({ id: 'student-1' }), { status: 200 });
    },
  };
  const env = { SB_URL: 'https://sb.test', SB_ANON: 'anon', SALT: 's' };
  const post = (body, token = 'good') =>
    handle(new Request('https://w/v1/act', { method: 'POST', headers: { authorization: `Bearer ${token}` },
      body: JSON.stringify(body) }), env, deps);

  assert.equal((await post({ channel: 'se-physics', post: 'x', action: 'react', value: '🔥' }, 'bad')).status, 401);
  const r = await post({ channel: 'se-physics', post: 'se-physics:2026-12-14:poll', action: 'poll', value: 1 });
  assert.equal(r.status, 200);
  assert.equal((await r.json()).post.my_choice, 1);
  assert.equal((await post({ channel: 'Bad Channel!', post: 'x', action: 'poll', value: 1 })).status, 400);
  const g = await handle(new Request('https://w/v1/counts?channel=se-physics&posts=se-physics:2026-12-14:poll',
    { headers: { authorization: 'Bearer good' } }), env, deps);
  assert.equal((await g.json())['se-physics:2026-12-14:poll'].my_choice, 1);
  assert.equal(objects.size, 1);
  // the founder's hidden list needs the admin token
  assert.equal((await handle(new Request('https://w/v1/hidden?channel=se-physics'), env, deps)).status, 404);
});
