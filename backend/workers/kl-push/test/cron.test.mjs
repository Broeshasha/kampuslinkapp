// Cron run with a fake Supabase + fake Firebase (no network): SQL test request -> push -> result written back.
import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import worker from '../worker.js';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const env = {
  SB_URL: 'https://sb.test',
  SB_SECRET: 'sb_secret_x',
  FCM_SA: JSON.stringify({
    client_email: 'x@y', project_id: 'p', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }),
};

function fakeFetch(fcmStatus, fcmBody) {
  const calls = [];
  globalThis.fetch = async (url, init) => {
    const body = init && init.body ? init.body : '';
    calls.push({ url: String(url), body });
    const u = String(url);
    const ok = (b, s = 200) => new Response(b === null ? null : JSON.stringify(b), { status: s });
    if (u.endsWith('/rpc/push_test_due')) return ok({ ids: [7], targets: [{ lang: 'fr', tokens: ['T1'] }] });
    if (u.endsWith('/rpc/push_test_done')) return new Response(null, { status: 204 });
    if (u.endsWith('/rpc/push_batch')) return ok([]);
    if (u.endsWith('/rpc/push_dead_tokens')) return ok(1);
    if (u.startsWith('https://oauth2.googleapis.com')) return ok({ access_token: 'g', expires_in: 3600 });
    if (u.startsWith('https://fcm.googleapis.com')) return new Response(fcmBody, { status: fcmStatus });
    throw new Error('unexpected ' + u);
  };
  return calls;
}

test('SQL test request: sent and result written', async () => {
  const calls = fakeFetch(200, '{"name":"m"}');
  await worker.scheduled({}, env, {});
  const fcm = calls.filter((c) => c.url.startsWith('https://fcm'));
  assert.equal(fcm.length, 1);
  assert.equal(JSON.parse(fcm[0].body).message.data.kind, 'test');
  const done = calls.find((c) => c.url.endsWith('/push_test_done'));
  assert.deepEqual(JSON.parse(done.body), { p_ids: [7], p_result: 'sent 1, failed 0, removed 0' });
});

test('Firebase refuses: result says why, token kept', async () => {
  const calls = fakeFetch(403, '{"error":{"status":"PERMISSION_DENIED","message":"no"}}');
  await worker.scheduled({}, env, {});
  const done = calls.find((c) => c.url.endsWith('/push_test_done'));
  assert.equal(JSON.parse(done.body).p_result, 'sent 0, failed 1, removed 0: 403 PERMISSION_DENIED');
  assert.equal(calls.some((c) => c.url.endsWith('/push_dead_tokens')), false);
});

test('nightly cron: only the streak close and then the buddy flames (SQL 200) run, no push', async () => {
  // the earlier tests start the autopilot in the background (no ctx.waitUntil here): let it finish first,
  // else its calls (hourly checks, depending on the clock) land in this test's fetch
  await new Promise((r) => setTimeout(r, 200));
  const calls = [];
  globalThis.fetch = async (url, init) => {
    calls.push(String(url));
    if (String(url).endsWith('/rpc/streak_close_day')) return new Response(JSON.stringify({ skipped: 'streak_rule is not qualify' }), { status: 200 });
    throw new Error('unexpected ' + url);
  };
  await worker.scheduled({ cron: '10 23 * * *' }, env, {});
  assert.deepEqual(calls, ['https://sb.test/rest/v1/rpc/streak_close_day', 'https://sb.test/rest/v1/rpc/buddy_nightly']);
});

test('nightly cron: a server error makes the run fail', async () => {
  globalThis.fetch = async () => new Response('boom', { status: 500 });
  await assert.rejects(() => worker.scheduled({ cron: '10 23 * * *' }, env, {}), /streak_close_day 500/);
});

test('15-min cron never calls the streak close', async () => {
  const calls = fakeFetch(200, '{"name":"m"}');
  await worker.scheduled({ cron: '*/15 * * * *' }, env, {});
  assert.equal(calls.some((c) => c.url.endsWith('/streak_close_day')), false);
});
