import test from 'node:test';
import assert from 'node:assert/strict';
import { dbLines, dbAlert, usageOf, cfUsage, cfLine, cfAlert, backupAge, backupLine, backupAlert, healthReport } from '../health.js';

const H = { db_mb: 233.4, lessons_mb: 150.2, students_mb: 61, active_7d: 300, mb_per_active: 0.203, top: [{ t: 'content_v2_items', mb: 70.4 }, { t: 'auth.users', mb: 3 }] };
const ANSWER = { data: { viewer: { accounts: [{
  workersInvocationsAdaptive: [{ sum: { requests: 21000 } }, { sum: { requests: 400 } }],
  r2OperationsAdaptiveGroups: [{ sum: { requests: 1200 }, dimensions: { actionType: 'PutObject' } }, { sum: { requests: 2_500_000 }, dimensions: { actionType: 'GetObject' } },
    { sum: { requests: 9e9 }, dimensions: { actionType: 'DeleteObject' } }, { sum: { requests: 1 }, dimensions: { actionType: 'SomethingNew' } }],
  r2StorageAdaptiveGroups: [{ max: { payloadSize: 1.5e9, metadataSize: 0 }, dimensions: { bucketName: 'a' } }, { max: { payloadSize: 5e8, metadataSize: 0 }, dimensions: { bucketName: 'b' } }],
}] } } };
const json = (x, status = 200) => new Response(JSON.stringify(x), { status });
const NOW = Date.parse('2026-12-27T07:00:00Z');
const run = (title, at) => ({ display_title: title, run_started_at: at });

test('database lines and the 350 MB alert', () => {
  assert.equal(dbLines(H, 500), 'Database: 233 MB of 500 (47%). Lessons 150 MB, students 61 MB\nPer active student: 0.203 MB (300 active in 7 days)\nBiggest tables: content_v2_items 70, auth.users 3 MB');
  assert.equal(dbLines(null, 500), null);
  assert.equal(dbAlert({ db_mb: 349.9 }, 500), null);
  assert.match(dbAlert({ db_mb: 350 }, 500), /70% of the 500 MB plan/);
  assert.doesNotMatch(dbLines({ ...H, active_7d: 0, mb_per_active: null }, 500), /Per active/);
});

test('Cloudflare: classes A and B, deletes are free, unknown = A; alert at 70 %', () => {
  const u = usageOf(ANSWER.data);
  assert.deepEqual(u, { workers: 21400, gb: 2, a: 1201, b: 2_500_000 });
  assert.equal(cfLine(u), 'Cloudflare: Workers 21k requests yesterday (21% of the free day). R2 2.0 of 10 GB, this month 1k writes (0%), 2.5 M reads (25%)');
  assert.equal(cfAlert(u), null);
  assert.equal(cfAlert({ ...u, workers: 70_000, gb: 8 }), 'Cloudflare is near a free limit: Workers requests yesterday 70%, R2 storage 80%. See the runbook, "Cloudflare near a limit".');
  assert.equal(usageOf({ viewer: { accounts: [] } }), null);
});

test('Cloudflare question: one call, the right days; no token = no call; errors hold no secret', async () => {
  let n = 0;
  const f = async (u, i) => { n++; const v = JSON.parse(i.body).variables; assert.equal(i.headers.authorization, 'Bearer tok');
    assert.deepEqual(v, { a: 'acc', day: '2026-12-26T00:00:00.000Z', end: '2026-12-27T00:00:00.000Z', month: '2026-12-01T00:00:00Z', recent: '2026-12-25T00:00:00.000Z' }); return json(ANSWER); };
  assert.equal((await cfUsage({ CF_ANALYTICS_TOKEN: 'tok', CF_ACCOUNT_ID: 'acc' }, '2026-12-26', f)).workers, 21400);
  assert.equal(await cfUsage({ CF_ACCOUNT_ID: 'acc' }, '2026-12-26', f), null);
  assert.equal(n, 1);
  for (const bad of [async () => json({ errors: [{ message: 'acc tok' }] }), async () => json({}, 403)]) {
    await assert.rejects(cfUsage({ CF_ANALYTICS_TOKEN: 'tok', CF_ACCOUNT_ID: 'acc' }, '2026-12-26', bad), (e) => !/tok|acc /.test(e.message));
  }
});

test('backup: only real backup runs count; old = alert; not switched on yet = silence', async () => {
  const f = (list) => async () => json({ workflow_runs: list });
  const good = await backupAge({}, NOW, f([run('Database backup (plan)', '2026-12-27T06:00:00Z'), run('Database backup (backup)', '2026-12-27T02:00:00Z')]));
  assert.equal(good, 5);
  assert.equal(backupLine(good), 'Database backup: OK');
  assert.equal(backupAlert(good), null);
  assert.match(backupAlert(await backupAge({}, NOW, f([run('Database backup (backup)', '2026-12-25T02:00:00Z')]))), /for 53 hours/);
  assert.equal(await backupAge({}, NOW, f([run('Database backup (plan)', '2026-12-27T06:00:00Z')])), null);
  assert.equal(await backupAge({}, NOW, async () => json({}, 404)), null);
  assert.equal(backupLine(null), null);
});

test('report: everything missing = no line, no alert, no error', async () => {
  const none = await healthReport({}, async () => { throw new Error('db_health 404 x'); }, '2026-12-26', NOW, async () => { throw new Error('network'); });
  assert.deepEqual(none, { lines: [], alerts: [] });
  const full = await healthReport({ CF_ANALYTICS_TOKEN: 't', CF_ACCOUNT_ID: 'a' }, async (e, fn) => (fn === 'db_health' ? { ...H, db_mb: 400 } : null), '2026-12-26', NOW,
    async (u) => (String(u).includes('graphql') ? json(ANSWER) : json({ workflow_runs: [run('Database backup (backup)', '2026-12-20T02:00:00Z')] })));
  assert.equal(full.lines.length, 3);
  assert.deepEqual(full.alerts.map((a) => a.key), ['db_size_high', 'db_backup_old']);
});
