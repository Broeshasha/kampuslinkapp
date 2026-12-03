// Telegram kick (telegram_kick.js): hours, request, never throws, never slows or fails the push run.
import test from 'node:test';
import assert from 'node:assert/strict';
import { kickTelegram, algiersHour, KICK_URL, logKick } from '../telegram_kick.js';
import worker from '../worker.js';

const at = (utc) => new Date(`2026-12-04T${utc}:00Z`);
const TOKEN = 'github_pat_TEST_ONLY_not_real';

function fake(handler) {
  const calls = [];
  globalThis.fetch = async (url, init) => {
    calls.push({ url: String(url), init });
    return handler(String(url), init);
  };
  return calls;
}

test('Algiers hour is UTC+1', () => {
  assert.equal(algiersHour(at('04:59')), 5);
  assert.equal(algiersHour(at('23:30')), 0);
});

test('no token: nothing is called', async () => {
  const calls = fake(() => { throw new Error('should not call'); });
  assert.deepEqual(await kickTelegram({}, at('12:00')), { kicked: false, why: 'no token' });
  assert.equal(calls.length, 0);
});

test('only 06:00-21:59 Algiers', async () => {
  const calls = fake(() => new Response(null, { status: 204 }));
  for (const t of ['04:59', '21:00', '22:30', '00:00']) {
    assert.equal((await kickTelegram({ GH_DISPATCH_TOKEN: TOKEN }, at(t))).kicked, false, t);
  }
  assert.equal(calls.length, 0);
  for (const t of ['05:00', '12:00', '20:45']) {
    assert.equal((await kickTelegram({ GH_DISPATCH_TOKEN: TOKEN }, at(t))).kicked, true, t);
  }
  assert.equal(calls.length, 3);
});

test('the request: workflow_dispatch on main, mode auto, token in the header only', async () => {
  const calls = fake(() => new Response(null, { status: 204 }));
  await kickTelegram({ GH_DISPATCH_TOKEN: ` ${TOKEN}\n` }, at('12:00'));
  const { url, init } = calls[0];
  assert.equal(url, KICK_URL);
  assert.equal(init.method, 'POST');
  assert.equal(init.headers.authorization, `Bearer ${TOKEN}`); // trimmed
  assert.deepEqual(JSON.parse(init.body), { ref: 'main', inputs: { mode: 'auto' } });
  assert.ok(!url.includes(TOKEN) && !init.body.includes(TOKEN));
  assert.ok(init.signal); // has a timeout
});

test('GitHub errors and timeouts never throw and never show the token', async () => {
  fake(() => new Response('{"message":"Bad credentials"}', { status: 401 }));
  assert.deepEqual(await kickTelegram({ GH_DISPATCH_TOKEN: TOKEN }, at('12:00')), { kicked: false, why: 'github 401' });
  fake(() => { const e = new Error('t'); e.name = 'TimeoutError'; throw e; });
  assert.deepEqual(await kickTelegram({ GH_DISPATCH_TOKEN: TOKEN }, at('12:00')), { kicked: false, why: 'timeout' });
  fake(() => { throw new TypeError(`fetch failed ${TOKEN}`); });
  const r = await kickTelegram({ GH_DISPATCH_TOKEN: TOKEN }, at('12:00'));
  assert.deepEqual(r, { kicked: false, why: 'network' });
  const logged = [];
  const orig = [console.log, console.error];
  console.log = console.error = (...a) => logged.push(a.join(' '));
  try { logKick(r); } finally { [console.log, console.error] = orig; }
  assert.ok(!logged.join('').includes(TOKEN));
});

test('a failing kick does not fail or block the push run', async () => {
  const waited = [];
  globalThis.fetch = async (url) => {
    const u = String(url);
    if (u.startsWith('https://api.github.com')) throw new TypeError('github down');
    if (u.endsWith('/rpc/push_test_due')) return new Response(JSON.stringify({ ids: [], targets: [] }), { status: 200 });
    if (u.endsWith('/rpc/push_batch')) return new Response('[]', { status: 200 });
    throw new Error('unexpected ' + u);
  };
  const env = { SB_URL: 'https://sb.test', SB_SECRET: 'x', FCM_SA: '{}', GH_DISPATCH_TOKEN: TOKEN };
  const orig = console.error;
  console.error = () => {};
  try {
    await worker.scheduled({ cron: '*/15 * * * *' }, env, { waitUntil: (p) => waited.push(p) });
    assert.equal(waited.length, 1);
    await Promise.all(waited); // resolves (never rejects)
  } finally { console.error = orig; }
});
