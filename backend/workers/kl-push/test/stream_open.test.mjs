// SQL 233: a bac stream opened -> one announcement to the students who asked to be told.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { streamOpenStep } from '../v2.js';

const NOW = Date.parse('2027-01-10T15:05:00Z');
const row = (x = {}) => ({ sid: 9, u: '00000000-0000-0000-0000-000000000001', kind: 'broadcast', form: 'stream_open', seq: 1, day: '2027-01-10', lang: 'fr',
  ref: 'stream:GE', params: null, exact_at: null, ttl_s: 3600, test: false, retry: false, recent_variants: [],
  tokens: [{ t: 'tok-aaaaaaaaaaaaaaaaaaaa', legacy: false, lang: 'ar' }, { t: 'tok-bbbbbbbbbbbbbbbbbbbb', legacy: false, lang: null }],
  broadcast: { id: 'stream_ge', route: '/profile/settings', title: { fr: 'Fhemt', en: 'Fhemt', ar: 'فهمت' },
    body: { fr: 'La filière Gestion et économie est maintenant ouverte.', en: 'The Management and economics stream is now open.', ar: 'شعبة تسيير واقتصاد متاحة الآن.' } }, ...x });
const run = async (sends) => {
  const calls = [], got = [];
  const r = await streamOpenStep({}, async (_, name) => { calls.push(name); return { mode: 'on', sends }; },
    { enqueue: async (h) => { got.push(...h); } }, { cfg: {}, paused: [] }, NOW);
  return { r, calls, got };
};

test('one message per phone, in the phone language, opens the settings', async () => {
  const { r, got } = await run([row()]);
  assert.deepEqual(r, { due: 1, handed: 1 });
  const [a, b] = got[0].items.map((i) => i.msg.message);
  assert.equal(a.notification.body, 'شعبة تسيير واقتصاد متاحة الآن.');
  assert.equal(b.notification.body, 'La filière Gestion et économie est maintenant ouverte.');
  assert.equal(b.data.route, '/profile/settings');
  assert.equal(b.android.notification.channel_id, 'announcements_v3');
  assert.ok(!JSON.stringify(got[0].items).includes('00000000-0000'));
});

test('nothing waiting = nothing sent; no Outbox = SQL is not asked (nobody is marked as told)', async () => {
  const { r, calls } = await run([]);
  assert.deepEqual(r, { due: 0 }); assert.deepEqual(calls, ['stream_open_due']);
  let asked = 0;
  await assert.rejects(streamOpenStep({}, async () => { asked++; }, null, { cfg: {}, paused: [] }, NOW));
  assert.equal(asked, 0);
});
