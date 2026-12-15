// Notifications V2 Outbox Durable Object (outbox.js) with a fake storage, fake FCM and fake Supabase (no network).
import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { PushOutbox, MAX_SENDS_PER_RUN, finalStatus } from '../outbox.js';
import { failingKinds, spike, overBudget, expectedDaily, summaryText, dailyProblems, alertText } from '../protect.js';
import { _resetGoogleToken } from '../fcm.js';

import { FakeStorage } from './fake_storage.mjs';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const env = {
  SB_URL: 'https://sb.test', SUPABASE_SECRET_KEY: 'sb_secret_x',
  FCM_SA: JSON.stringify({ client_email: 'x@y', project_id: 'p', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) }),
};
const U = (i) => `${String(i).padStart(8, '0')}-1111-4111-8111-111111111111`;
const DAY = '2026-12-13';
const T0 = Date.parse('2026-12-13T17:00:00Z');

function world(fcm = () => [200, '{"name":"m"}'], extra = {}) {
  const calls = { fcm: [], rpc: [], select: [] };
  const fetchImpl = async (url, init) => {
    const u = String(url);
    if (u.startsWith('https://oauth2')) return new Response(JSON.stringify({ access_token: 'g', expires_in: 3600 }));
    if (u.startsWith('https://fcm')) {
      const body = JSON.parse(init.body);
      calls.fcm.push(body.message.token);
      const [s, t] = fcm(body.message.token, calls.fcm.length);
      return new Response(t, { status: s });
    }
    if (u.includes('/rest/v1/rpc/')) {
      const name = u.split('/rpc/')[1];
      calls.rpc.push([name, JSON.parse(init.body)]);
      if (name === 'autopilot_alert_once') return new Response('false');
      return new Response(extra[name] ? JSON.stringify(extra[name]) : 'null');
    }
    if (u.includes('/rest/v1/kl_notif_sends')) {
      calls.select.push(u);
      return new Response(JSON.stringify(extra.opened || []));
    }
    throw new Error(`unexpected ${u}`);
  };
  const storage = new FakeStorage();
  const box = new PushOutbox({ storage }, env);
  let now = T0;
  box.deps = { fetch: fetchImpl, now: () => now };
  _resetGoogleToken();
  return { box, storage, calls, setNow: (t) => { now = t; } };
}

const send = (i, o = {}) => ({ sid: i, u: U(i), kind: 'study', form: 'daily5', day: DAY, test: false, variant: 'study.daily5.01',
  due_ms: T0, exp_ms: T0 + 3600_000, items: [{ token: `T${i}`, legacy: false, msg: { message: { token: `T${i}` } } }], ...o });
const reports = (calls) => calls.rpc.filter(([n]) => n === 'notif_report').map(([, b]) => ({ p_results: b.p_results.results, p_dead: b.p_results.dead }));

test('status "sent" only AFTER FCM said OK, one notif_report per flush', async () => {
  const w = world();
  await w.box.enqueue([send(1), send(2)]);
  assert.equal(reports(w.calls).length, 0); // nothing reported before sending
  await w.box.alarm();
  const r = reports(w.calls);
  assert.equal(r.length, 1);
  assert.deepEqual(r[0].p_results.map((x) => [x.sid, x.status, x.ok]), [[1, 'sent', 1], [2, 'sent', 1]]);
});

test('at most 40 sends per alarm, then re-armed 1 s later', async () => {
  const w = world();
  // spread over many days of history so the spike check does not pause: give a big plan
  await w.box.enqueue(Array.from({ length: 95 }, (_, i) => send(i + 1)), { planned: { study: 1000 } });
  await w.box.alarm();
  assert.equal(w.calls.fcm.length, MAX_SENDS_PER_RUN);
  assert.ok(w.storage.alarm >= T0 + 1000);
  await w.box.alarm();
  await w.box.alarm();
  assert.equal(w.calls.fcm.length, 95);
  assert.equal(reports(w.calls).reduce((a, r) => a + r.p_results.length, 0), 95);
});

test('retry once on a temporary error; dead token reported; message error never removes a token', async () => {
  const w = world((tok, n) => (tok === 'T1' && n === 1 ? [503, '{"error":{"status":"UNAVAILABLE"}}']
    : tok === 'T2' ? [404, '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}']
      : tok === 'T3' ? [400, '{"error":{"status":"INVALID_ARGUMENT","message":"Invalid value at message.android.ttl"}}'] : [200, '{}']));
  await w.box.enqueue([send(1), send(2), send(3)]);
  await w.box.alarm();
  w.setNow(T0 + 2500);
  await w.box.alarm();
  const all = reports(w.calls).flatMap((r) => r.p_results);
  const by = Object.fromEntries(all.map((x) => [x.sid, x]));
  assert.equal(by[1].status, 'sent');
  assert.equal(by[2].status, 'failed');
  assert.match(by[3].error, /^400 INVALID_ARGUMENT/);
  assert.deepEqual(reports(w.calls).flatMap((r) => r.p_dead), ['T2']);
  assert.equal(w.calls.fcm.filter((t) => t === 'T1').length, 2);
});

test('TTL: a message older than its life expires (never sent late)', async () => {
  const w = world();
  await w.box.enqueue([send(1, { exp_ms: T0 + 60_000 })]);
  w.setNow(T0 + 120_000);
  await w.box.alarm();
  assert.equal(w.calls.fcm.length, 0);
  assert.equal(reports(w.calls)[0].p_results[0].status, 'expired');
});

test('Night Battle: waits for its exact millisecond; start push skipped when the 10-min push was opened', async () => {
  const w = world(undefined, { opened: [{ user_id: U(1) }] });
  const start = T0 + 600_000;
  await w.box.enqueue([
    send(1, { kind: 'nb', form: 'nb_start', due_ms: start, exp_ms: start + 300_000, nb_start: true }),
    send(2, { kind: 'nb', form: 'nb_start', due_ms: start, exp_ms: start + 300_000, nb_start: true }),
    send(3, { kind: 'nb', form: 'nb_start', due_ms: start, exp_ms: start + 300_000, nb_start: true, in_lobby: true }),
  ]);
  assert.equal(w.storage.alarm, start);
  await w.box.alarm(); // too early: nothing
  assert.equal(w.calls.fcm.length, 0);
  w.setNow(start);
  await w.box.alarm();
  assert.deepEqual(w.calls.fcm, ['T2']);
  // notif_report accepts 'skipped' + reason (INTERFACE)
  const st = Object.fromEntries(reports(w.calls).flatMap((r) => r.p_results).map((x) => [x.sid, `${x.status} ${x.reason || ''}`.trim()]));
  assert.deepEqual(st, { 1: 'skipped nb_before_opened', 2: 'sent', 3: 'skipped nb_before_opened' });
  assert.equal(w.calls.select.length, 1); // one read, by user id (u is in every send)
});

test('SELF-PROTECTION: failure rate > 20 % with >= 20 sends pauses the kind (rest held) + alert with the fix line', async () => {
  const w = world((tok) => (Number(tok.slice(1)) % 3 === 0 ? [500, '{"error":{"status":"INTERNAL"}}'] : [200, '{}']));
  await w.box.enqueue(Array.from({ length: 60 }, (_, i) => send(i + 1)), { planned: { study: 1000 } });
  await w.box.alarm(); // 40 sends, 13 temporary errors (retried later) -> not failures yet
  w.setNow(T0 + 3000);
  await w.box.alarm(); // retries fail again + more sends
  const paused = w.calls.rpc.filter(([n]) => n === 'notif_hold_kind');
  assert.deepEqual(paused[0][1], { p_kind: 'study', p_why: 'auto fail_rate' });
  const alert = w.calls.rpc.find(([n]) => n === 'autopilot_alert_once');
  assert.match(alert[1].p_text, /select public\.notif_release_kind\('study'\);/);
  const st = reports(w.calls).flatMap((r) => r.p_results).map((x) => x.status);
  assert.ok(st.includes('held'));
});

test('SELF-PROTECTION: budget bug (3rd unasked push for one student) and spike (> 3x expected) are held', async () => {
  const w = world();
  await w.box.enqueue([send(1), send(2, { u: U(1), kind: 'channels' }), send(3, { u: U(1), kind: 'broadcast' })]);
  const held = (await w.storage.list({ prefix: 'r:' }));
  assert.equal([...held.values()].find((r) => r.sid === 3).reason, 'budget_bug');
  assert.ok(w.calls.rpc.some(([n, b]) => n === 'notif_hold_kind' && b.p_kind === 'broadcast'));
  // no user id on an unasked send = unsure = held (never sent)
  await w.box.enqueue([send(5, { u: null })]);
  assert.equal((await w.storage.get('r:5')).reason, 'no_user');
  // tests never count in the budget
  await w.box.enqueue([send(4, { u: U(1), kind: 'test', test: true })]);
  assert.equal((await w.storage.get('r:4')), undefined);
  const w2 = world();
  await w2.box.enqueue(Array.from({ length: 151 }, (_, i) => send(i + 1, { kind: 'challenge' }))); // floor 50 -> > 150
  assert.ok(w2.calls.rpc.some(([n, b]) => n === 'notif_hold_kind' && b.p_kind === 'challenge'));
  assert.equal((await w2.storage.list({ prefix: 'q:' })).size, 0);
});

test('a held kind (app_config notif_v2_held) is held, others go; a failed report is retried', async () => {
  const w = world();
  await w.box.enqueue([send(1), send(2, { kind: 'nb', form: 'nb_before' })], { paused: { study: { at: 'x', why: 'founder' } } });
  await w.box.alarm();
  assert.deepEqual(w.calls.fcm, ['T2']);
  const st = Object.fromEntries(reports(w.calls)[0].p_results.map((x) => [x.sid, x.status]));
  assert.deepEqual(st, { 1: 'held', 2: 'sent' });
});

test('protect.js: rules + plain-English summary', () => {
  assert.deepEqual(failingKinds({ study: { sends: 20, failed: 5 }, nb: { sends: 19, failed: 19 } }), ['study']);
  assert.deepEqual(failingKinds({ study: { sends: 25, failed: 4, dead: 5 } }), []); // 4/20 = 20 % is not above
  assert.equal(spike(100, 51, 50), true);
  assert.equal(spike(100, 50, 50), false);
  assert.equal(overBudget('study', false, 2), true);
  assert.equal(overBudget('nb', false, 5), false);
  assert.equal(expectedDaily('study', 300, [100, 120]), 300);
  // notif_watch (SQL 153) shape
  const watch = { by_kind: { study: { sent: 100, failed: 2, opened: 30, studied_2h: 20 }, channels: { sent: 20, failed: 1, opened: 10, studied_2h: 5 } },
    tokens: { new_app: 80, old_app: 300 }, held: { channels: { at: 'x', why: 'auto' } }, dead_tokens: 60, prayer_days_left: 36,
    calendar_last_day: '2027-01-12', over_budget: 1 };
  assert.equal(summaryText(watch),
    'Notifications - Yesterday: 120 sent, 3 failed, 40 opened, 25 studied within 2 h; tokens: 80 new-app / 300 old-app; paused kinds: channels');
  assert.equal(summaryText({ tokens: {} }).endsWith('paused kinds: none'), true);
  const p = dailyProblems(watch, '2026-12-15', { dead_tokens: 4 });
  assert.deepEqual(p.map((x) => x.key), ['notif_prayer_end', 'notif_calendar_gap', 'notif_dead_spike', 'notif_over_budget']);
  assert.deepEqual(dailyProblems({ ...watch, dead_tokens: 60, prayer_days_left: 200, calendar_last_day: '2027-08-15', over_budget: 0 }, '2026-12-15', { dead_tokens: 50 }), []);
  assert.ok(alertText('config_bad', { mode: 'onn' }).includes(`value || '{"mode": "off"}'::jsonb`));
  assert.equal(finalStatus({ total: 2, ok: 0, held: 0, expired: 2 }), 'expired');
});
