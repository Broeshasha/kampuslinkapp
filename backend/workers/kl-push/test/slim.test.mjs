import test from 'node:test';
import assert from 'node:assert/strict';
import { slimLines, slimAlert, slimReport, keyDays, mustStart, keepalive } from '../slim.js';

const NOW = Date.parse('2027-03-01T07:00:00Z');
const D = { db_mb: 212, days: 28, mb_per_week: 4.7, weeks_to_400: 40, bloat: [] };
const state = (x = {}) => ({ master: false, skills: { slim_raw: { on: false, halted: false }, slim_brain: { on: true, halted: false } },
  last_run: { mode: 'report', status: 'ok', started_at: '2027-03-01T03:30:00Z', summary: { skills: { slim_raw: { units: 0, would: 3 } } } }, last_good: '2027-03-01T03:31:00Z', ...x });

test('lines: report mode, live, halted, forecast', () => {
  assert.deepEqual(slimLines(state(), D), ['Size forecast: 400 MB in about 40 weeks (+4.7 MB a week)', 'Autopilot: report only, last run OK, 3 units would go']);
  const live = state({ master: true, skills: { slim_raw: { on: true }, slim_logs: { on: false, halted: true } },
    last_run: { mode: 'live', status: 'failed', summary: { skills: { slim_raw: { units: 5 } } } } });
  assert.equal(slimLines(live, null)[0], 'Autopilot: on (1 skills), last run failed, 5 units done. STOPPED until you clear it: slim_logs');
  assert.match(slimLines(null, { ...D, weeks_to_400: null, mb_per_week: null, days: 3 })[0], /after 14 days \(now 3\)/);
  assert.match(slimLines(null, { ...D, weeks_to_400: null, mb_per_week: -2 })[0], /not growing/);
  assert.match(slimLines(null, { ...D, weeks_to_400: 0 })[0], /already above/);
  assert.match(slimLines(null, { ...D, weeks_to_400: 999 })[0], /years away/);
  assert.deepEqual(slimLines(null, null), []);
});

test('dead-man alarm: 36 hours, also when it never had a good run; silent before the first run', () => {
  assert.equal(slimAlert(state(), NOW), null);
  assert.match(slimAlert(state({ last_good: '2027-02-27T03:31:00Z' }), NOW), /for 51 hours/);
  assert.match(slimAlert(state({ last_good: null, last_run: { started_at: '2027-02-27T03:31:00Z' } }), NOW), /for 51 hours/);
  assert.equal(slimAlert({ last_run: null }, NOW), null);
  assert.equal(slimAlert(null, NOW), null);
});

test('safe to switch on: yes only with the clean judgement of a good run; never for a skill that is on', () => {
  const k = (yes, why) => ({ units: 0, would: 0, safe: { yes, why } });
  const s = state({ last_run: { mode: 'report', status: 'ok', summary: { skills: { slim_raw: k(true, '7 of 7 clean nights'), slim_logs: k(false, '3 of 7 clean nights'), slim_brain: k(true, 'x'), "slim_x'; drop": k(true, 'x') } } } });
  s.skills.slim_logs = { on: false };
  assert.deepEqual(slimLines(s, null).slice(1), [
    "SAFE TO SWITCH ON slim_raw: yes (7 of 7 clean nights). SQL: update public.app_config set value = 'true'::jsonb where key in ('slim_autopilot', 'slim_raw');",
    'SAFE TO SWITCH ON slim_logs: no (3 of 7 clean nights)']);
  s.skills.slim_raw.halted = true;
  assert.match(slimLines(s, null)[1], /slim_raw: no/);
  s.last_run.status = 'failed';
  assert.equal(slimLines(s, null).length, 1);
});

test('SQL not run: no line, no alert, no error', async () => {
  assert.deepEqual(await slimReport({}, () => { throw new Error('404'); }, NOW), { lines: [], alerts: [] });
});

test('key end date: two known forms, everything else = unknown', () => {
  assert.equal(keyDays('2027-03-15 07:30:00 UTC', NOW), 14);
  assert.equal(keyDays('2027-02-20 07:30:00 +0000', NOW) < 0, true);
  for (const x of [null, '', 'never', '15/03/2027']) assert.equal(keyDays(x, NOW), null);
});

const T = 'Database backup (backup)';
const r = (created_at, conclusion, status = 'completed', display_title = T) => ({ created_at, conclusion, status, display_title });
test('start only a job that is live and did not run tonight', () => {
  const old = r('2027-02-28T01:50:00Z', 'success');
  assert.equal(mustStart([old], T, NOW), true);
  assert.equal(mustStart([r('2027-03-01T01:50:00Z', 'success'), old], T, NOW), false);
  assert.equal(mustStart([r('2027-03-01T01:50:00Z', null, 'in_progress'), old], T, NOW), false);
  assert.equal(mustStart([r('2027-03-01T01:50:00Z', 'failure'), old], T, NOW), true);
  assert.equal(mustStart([1, 2, 3].map(() => r('2027-03-01T01:50:00Z', 'failure')).concat(old), T, NOW), false);
  assert.equal(mustStart([r('2027-02-28T01:50:00Z', 'success', 'completed', 'Database backup (plan)')], T, NOW), false);
  assert.equal(mustStart([], T, NOW), false);
});

function github({ states = {}, runs = [r('2027-02-28T01:50:00Z', 'success')], enable = 204, header = null }) {
  const calls = [];
  const f = async (url, i = {}) => {
    const p = String(url).split('/actions/')[1];
    calls.push(`${i.method || 'GET'} ${p}`);
    if (p.startsWith('workflows?')) {
      return new Response(JSON.stringify({ workflows: ['db_backup.yml', 'slim_autopilot.yml', 'daily5.yml'].map((n, id) => ({ id, path: `.github/workflows/${n}`, state: states[n] || 'active' })) }),
        { headers: header ? { 'github-authentication-token-expiration': header } : {} });
    }
    if (p.endsWith('/enable')) return new Response(null, { status: enable });
    if (p.endsWith('/dispatches')) return new Response(null, { status: 204 });
    return new Response(JSON.stringify({ workflow_runs: runs }));
  };
  return { f, calls };
}
async function tick(opts, at = '2027-03-01T03:20:00Z') {
  const g = github(opts), sent = [], keep = globalThis.fetch;
  globalThis.fetch = g.f;                                 // dispatch() of autopilot.js uses the global one
  try {
    const log = await keepalive({ GH_DISPATCH_TOKEN: 'x' }, async (e, fn, a) => { sent.push(a.p_key); return true; }, new Date(at), g.f);
    return { log, sent, calls: g.calls };
  } finally { globalThis.fetch = keep; }
}

test('keepalive: once a night per job; switched off by GitHub = on again, by a person = left alone', async () => {
  assert.equal((await tick({}, '2027-03-01T12:00:00Z')).log, null);
  const a = await tick({ states: { 'daily5.yml': 'disabled_inactivity', 'db_backup.yml': 'disabled_inactivity' } });
  assert.deepEqual(a.log.enabled, ['db_backup.yml', 'daily5.yml']);
  assert.deepEqual(a.log.started.map((x) => x.workflow), ['db_backup.yml']);
  assert.ok(a.calls.indexOf('PUT workflows/0/enable') < a.calls.indexOf('POST workflows/db_backup.yml/dispatches'));
  const b = await tick({ states: { 'db_backup.yml': 'disabled_manually' } });
  assert.deepEqual([b.log.enabled, b.log.started], [[], []]);
  const c = await tick({ states: { 'daily5.yml': 'disabled_inactivity' }, enable: 403 });
  assert.deepEqual(c.sent, ['jobs_switched_off']);
  const d = await tick({}, '2027-03-01T05:20:00Z');
  assert.deepEqual(d.log.started, []);                    // the autopilot never ran with its own title: not live yet
});

test('keepalive: key warning, no key, dead key', async () => {
  assert.deepEqual((await tick({ header: '2027-03-15 04:30:00 UTC' })).sent, ['key_github_ends']);
  assert.deepEqual((await tick({ header: '2027-03-20 04:30:00 UTC' })).sent, []);
  for (const d of ['02', '05', '06', '08']) assert.deepEqual((await tick({ header: `2027-03-${d} 04:30:00 UTC` })).sent, ['key_github_ends']); // every day of the last week
  assert.deepEqual((await tick({ header: '2027-03-10 04:30:00 UTC' })).sent, []);
  assert.equal((await tick({ header: '2027-03-20 04:30:00 UTC' })).log.key_ends, '2027-03-20');
  assert.equal((await tick({})).log.key_ends, 'no date from GitHub');
  assert.deepEqual(await keepalive({}, null, new Date('2027-03-01T03:20:00Z')), { why: 'no token' });
  assert.deepEqual(await keepalive({ GH_DISPATCH_TOKEN: 'x' }, null, new Date('2027-03-01T03:20:00Z'), async () => new Response('', { status: 401 })), { why: 'github 401' });
});

test('deployed early (SQL 246 not run, SLIM_LIVE not set): no line, no alarm, the autopilot is never started, the backup keepalive works', async () => {
  const absent = async () => { throw new Error('404 slim_state'); };
  for (const h of [0, 40, 24 * 90]) assert.deepEqual(await slimReport({}, absent, NOW + h * 3600_000), { lines: [], alerts: [] });
  const N = 'Database autopilot (night)';
  // SLIM_LIVE not set: GitHub writes the timed run as "skipped"; runs by hand have another title
  const runs = [r('2027-02-28T03:50:00Z', 'skipped', 'completed', N), r('2027-02-27T10:00:00Z', 'success', 'completed', 'Database autopilot (report)'), r('2027-02-27T11:00:00Z', 'success', 'completed', 'Database autopilot (rehearsal)')];
  const a = await tick({ runs }, '2027-03-01T05:20:00Z');
  assert.deepEqual([a.log.started, a.log.failed, a.sent], [[], [], []]);
  assert.ok(!a.calls.some((c) => c.startsWith('POST')));
  const b = await tick({ states: { 'db_backup.yml': 'disabled_inactivity' } });
  assert.deepEqual([b.log.enabled, b.log.started.map((x) => x.workflow), b.sent], [['db_backup.yml'], ['db_backup.yml'], []]);
});
