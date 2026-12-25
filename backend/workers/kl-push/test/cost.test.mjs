import test from 'node:test';
import assert from 'node:assert/strict';
import { readCounter, addReading, costOf, costLine, costAlert, costStep, planGbOf } from '../cost.js';

const M = (n) => `# TYPE node_network_transmit_bytes_total counter\nnode_network_transmit_bytes_total{service_type="db",device="lo"} 9e+12\nnode_network_transmit_bytes_total{service_type="db",device="ens5"} ${n}\nother 5\n`;

test('counter: network card only, never the inner one', () => {
  assert.equal(readCounter(M('5.236508914e+09')), 5236508914);
  assert.equal(readCounter('nothing'), null);
});

test('readings add up per day; a restarted server does not give a negative number', () => {
  let s = addReading(null, '2026-12-25', 1000);
  assert.deepEqual(s.days, {});
  s = addReading(s, '2026-12-25', 1500);
  s = addReading(s, '2026-12-26', 1700);
  s = addReading(s, '2026-12-26', 40);
  assert.deepEqual(s.days, { '2026-12-25': 500, '2026-12-26': 240 });
  assert.equal(s.first, '2026-12-25');
  assert.deepEqual(addReading(s, '2026-12-26', null).days, s.days);
});

test('line and alert: the first (part) day does not count, alert only above 70 %', () => {
  const s = { first: '2026-12-25', last: 1, days: { '2026-12-25': 9e9, '2026-12-26': 100e6, '2026-12-27': 140e6 } };
  assert.equal(costOf(s, '2026-12-25', 5), null);
  const c = costOf(s, '2026-12-27', 5);
  assert.equal(costLine(c, 5), 'Supabase data out: 140 MB yesterday, on the way to 3.6 GB in 30 days = 72% of the 5 GB plan');
  assert.match(costAlert(c, 5), /72% of the 5 GB plan/);
  assert.equal(costAlert(costOf(s, '2026-12-27', 250), 250), null);
  assert.equal(planGbOf({}), 5);
  assert.equal(planGbOf({ SUPABASE_EGRESS_GB: '250' }), 250);
});

test('hourly step: one call, saved in the Outbox; the key is never in an error', async () => {
  const mem = {}; const box = { get: async (k) => mem[k], set: async (k, v) => { mem[k] = v; } };
  const f = async (u, i) => { assert.ok(u.endsWith('/customer/v1/privileged/metrics')); assert.match(i.headers.authorization, /^Basic /); return new Response(M('100')); };
  await costStep({ SB_URL: 'https://x' }, box, '2026-12-25', f, 'secret-key');
  assert.equal(mem.egress.last, 100);
  await assert.rejects(costStep({ SB_URL: 'https://x' }, box, '2026-12-25', async () => new Response('', { status: 401 }), 'secret-key'), (e) => !/secret/.test(e.message));
});
