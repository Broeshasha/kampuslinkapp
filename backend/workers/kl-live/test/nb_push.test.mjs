// Night Battle reminder backup (src/nb_push.js): topic per game, data-only message, sent once at lobby open.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nbTopic, nbMessage, nbReminderDue, sendNbReminder, _resetTokenCache } from '../src/nb_push.js';

const starts = Date.UTC(2026, 11, 13, 19, 30); // 20:30 Algiers
const LOBBY = 10 * 60 * 1000;

test('topic: shared night -> nb_shared, a stream game -> nb_<stream>, test / odd games -> none', () => {
  assert.equal(nbTopic({ id: 'nb-2026-12-15-all', streams: ['se', 'm', 'mtm'], shared: true }), 'nb_shared');
  assert.equal(nbTopic({ id: 'nb-2026-12-15-all', streams: ['se', 'm', 'mtm'] }), 'nb_shared');
  assert.equal(nbTopic({ id: 'nb-2026-12-13-se', streams: ['se'], shared: false }), 'nb_se');
  assert.equal(nbTopic({ id: 'nb-2026-12-13-mtm', streams: ['mtm'] }), 'nb_mtm');
  assert.equal(nbTopic({ id: 'test-1', streams: ['se'] }), null);
  assert.equal(nbTopic({ id: 'old-weekly' }), null);
  assert.equal(nbTopic({ id: 'x', streams: ['SE!'] }), null);
  assert.equal(nbTopic(null), null);
});

test('message: data only (no notification block), strings, high priority, short TTL', () => {
  const m = nbMessage('nb_se', { id: 'nb-2026-12-13-se', starts_at: starts }, starts - LOBBY).message;
  assert.equal(m.topic, 'nb_se');
  assert.equal(m.notification, undefined);
  assert.equal(m.android.notification, undefined);
  assert.deepEqual(m.data, { kind: 'nb', game_id: 'nb-2026-12-13-se', starts_at: String(starts) });
  assert.equal(m.android.priority, 'high');
  assert.equal(m.android.ttl, '900s'); // 10 min to the start + 5 min
});

test('due once, at lobby open, never after the start', () => {
  const g = { starts_at: starts };
  assert.equal(nbReminderDue(g, starts - LOBBY - 60000, LOBBY, false), false);
  assert.equal(nbReminderDue(g, starts - LOBBY, LOBBY, false), true);
  assert.equal(nbReminderDue(g, starts - LOBBY + 2000, LOBBY, true), false);
  assert.equal(nbReminderDue(g, starts - 60000, LOBBY, false), true); // armed late: still before the start
  assert.equal(nbReminderDue(g, starts, LOBBY, false), false);
});

test('no FCM_SA secret or no topic: nothing sent, no fetch', async () => {
  let calls = 0;
  const f = async () => { calls++; return new Response('{}'); };
  assert.deepEqual(await sendNbReminder({}, { id: 'nb-d-se', streams: ['se'], starts_at: starts }, f),
    { sent: false, reason: 'no_secret' });
  assert.deepEqual(await sendNbReminder({ FCM_SA: '{}' }, { id: 'test-x', streams: ['se'], starts_at: starts }, f),
    { sent: false, reason: 'no_topic' });
  assert.equal(calls, 0);
});

test('sends ONE message to the topic with the Google token (fake key, fake fetch)', async () => {
  _resetTokenCache();
  const kp = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048,
    publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  const der = Buffer.from(await crypto.subtle.exportKey('pkcs8', kp.privateKey)).toString('base64');
  const sa = { project_id: 'demo', client_email: 'x@demo.iam',
    private_key: `-----BEGIN PRIVATE KEY-----\n${der}\n-----END PRIVATE KEY-----\n` };
  const seen = [];
  const f = async (url, init) => {
    seen.push({ url: String(url), init });
    if (String(url).includes('oauth2')) return new Response(JSON.stringify({ access_token: 'AT', expires_in: 3600 }));
    return new Response('{"name":"m1"}');
  };
  const game = { id: 'nb-d-all', streams: ['se', 'm'], shared: true, starts_at: starts };
  const r = await sendNbReminder({ FCM_SA: JSON.stringify(sa) }, game, f);
  assert.deepEqual(r, { sent: true, topic: 'nb_shared' });
  assert.equal(seen.length, 2);
  assert.equal(seen[1].url, 'https://fcm.googleapis.com/v1/projects/demo/messages:send');
  assert.equal(seen[1].init.headers.authorization, 'Bearer AT');
  const body = JSON.parse(seen[1].init.body);
  assert.equal(body.message.topic, 'nb_shared');
  assert.equal(body.message.data.kind, 'nb');
  assert.equal(body.message.notification, undefined);
});

test('bad secret or FCM error: not sent, never throws', async () => {
  _resetTokenCache();
  const r = await sendNbReminder({ FCM_SA: 'not json' }, { id: 'nb-d-se', streams: ['se'], starts_at: starts });
  assert.equal(r.sent, false);
  const f = async (url) => (String(url).includes('oauth2')
    ? new Response('nope', { status: 401 }) : new Response('{}'));
  const sa = { project_id: 'demo', client_email: 'x', private_key: 'AAAA' };
  const r2 = await sendNbReminder({ FCM_SA: JSON.stringify(sa) }, { id: 'nb-d-se', streams: ['se'], starts_at: starts }, f);
  assert.equal(r2.sent, false);
});

async function fakeSa() {
  const kp = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048,
    publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  const der = Buffer.from(await crypto.subtle.exportKey('pkcs8', kp.privateKey)).toString('base64');
  return { project_id: 'demo', client_email: 'x@demo.iam',
    private_key: `-----BEGIN PRIVATE KEY-----\n${der}\n-----END PRIVATE KEY-----\n` };
}

const tokenOk = () => new Response(JSON.stringify({ access_token: 'AT', expires_in: 3600 }));

test('message carries the analytics label nb_reminder (Firebase console: sent / delivered)', () => {
  const m = nbMessage('nb_se', { id: 'nb-2026-12-13-se', starts_at: starts }, starts - LOBBY).message;
  assert.deepEqual(m.fcm_options, { analytics_label: 'nb_reminder' });
});

test('FCM 503 then 200: one retry, sent', async () => {
  _resetTokenCache();
  const sa = await fakeSa();
  let sends = 0;
  const f = async (url) => {
    if (String(url).includes('oauth2')) return tokenOk();
    sends++;
    return sends === 1 ? new Response('{}', { status: 503 }) : new Response('{"name":"m1"}');
  };
  const game = { id: 'nb-d-se', streams: ['se'], starts_at: starts };
  const r = await sendNbReminder({ FCM_SA: JSON.stringify(sa) }, game, f, 1);
  assert.deepEqual(r, { sent: true, topic: 'nb_se' });
  assert.equal(sends, 2);
});

test('FCM 400: no retry, the FCM status is in the reason (no secret)', async () => {
  _resetTokenCache();
  const sa = await fakeSa();
  let sends = 0;
  const f = async (url) => {
    if (String(url).includes('oauth2')) return tokenOk();
    sends++;
    return new Response(JSON.stringify({ error: { status: 'INVALID_ARGUMENT' } }), { status: 400 });
  };
  const game = { id: 'nb-d-se', streams: ['se'], starts_at: starts };
  const r = await sendNbReminder({ FCM_SA: JSON.stringify(sa) }, game, f, 1);
  assert.deepEqual(r, { sent: false, reason: 'fcm 400 INVALID_ARGUMENT' });
  assert.equal(sends, 1);
});
