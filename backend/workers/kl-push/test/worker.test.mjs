// node --test backend/workers/kl-push/test
import test from 'node:test';
import assert from 'node:assert/strict';
import { isDeadToken, errorLabel, fcmMessage } from '../worker.js';

const fcm = (status, errorCode, message) =>
  JSON.stringify({ error: { code: status, message, status: 'X', details: [{ errorCode }] } }).replace('"X"', `"${errorCode === 'UNREGISTERED' ? 'NOT_FOUND' : 'INVALID_ARGUMENT'}"`);

test('phone gone -> token removed', () => {
  assert.equal(isDeadToken(404, fcm(404, 'UNREGISTERED', 'Requested entity was not found.')), true);
  assert.equal(isDeadToken(400, fcm(400, 'INVALID_ARGUMENT', 'The registration token is not a valid FCM registration token')), true);
});

test('bad MESSAGE never removes the token', () => {
  assert.equal(isDeadToken(400, fcm(400, 'INVALID_ARGUMENT', 'Invalid value at \'message.android.ttl\'')), false);
  assert.equal(isDeadToken(401, '{"error":{"status":"UNAUTHENTICATED"}}'), false);
  assert.equal(isDeadToken(500, 'internal'), false);
  assert.equal(isDeadToken(429, '{"error":{"status":"RESOURCE_EXHAUSTED"}}'), false);
});

test('error label is short and has no token', () => {
  const token = 'fAKEtoken123:APA91bHsecret';
  const label = errorLabel(400, fcm(400, 'INVALID_ARGUMENT', `bad ${token}`));
  assert.equal(label, '400 INVALID_ARGUMENT');
  assert.ok(!label.includes(token));
});

test('test push: short life, own tag; reminder unchanged', () => {
  const t = fcmMessage('tok', { kind: 'test', title: 'K', body: 'b' }).message;
  assert.equal(t.android.ttl, '600s');
  assert.equal(t.android.notification.tag, 'kl_test');
  assert.equal(t.data.kind, 'test');
  const r = fcmMessage('tok', { title: 'K', body: 'b' }).message;
  assert.equal(r.android.ttl, '21600s');
  assert.equal(r.android.notification.tag, 'kl_study');
  assert.equal(r.android.notification.channel_id, 'study_reminders');
  assert.equal(r.data.kind, 'comeback');
});

test('comeback push with a question: the id travels as data (text), nothing else', () => {
  const m = fcmMessage('tok', { kind: 'comeback', title: 'Fhemt', body: '7 of 10', question_id: 1234 }).message;
  assert.deepEqual(m.data, { kind: 'comeback', question_id: '1234' });
  const n = fcmMessage('tok', { kind: 'comeback', title: 'Fhemt', body: 'b', question_id: null }).message;
  assert.deepEqual(n.data, { kind: 'comeback' });
});

test('SQL 105: a channel push carries its channel and its own tag', () => {
  const m = fcmMessage('tok', { kind: 'channel', title: 'Fhemt', body: 'b', channel: 'se-physics' }).message;
  assert.deepEqual(m.data, { kind: 'channel', channel: 'se-physics' });
  assert.equal(m.android.notification.tag, 'kl_ch_se-physics');
  const d = fcmMessage('tok', { kind: 'daily5', title: 'Fhemt', body: 'b' }).message;
  assert.equal(d.android.notification.tag, 'kl_study');
});
