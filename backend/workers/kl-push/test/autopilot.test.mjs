// Autopilot (autopilot.js): dispatch times, problems in plain English, circuit breaker, alerts once, never throws.
import test from 'node:test';
import assert from 'node:assert/strict';
import { algiers, dueDispatches, findProblems, circuitBreak, alertOnce, summaryText, autopilotTick,
  telegramSentToday, dispatch, signupSpike } from '../autopilot.js';

// 2026-12-06 is a Sunday. Times are UTC (Algiers = UTC+1).
const at = (day, utc) => new Date(`${day}T${utc}:00Z`);
const SUN = '2026-12-06', MON = '2026-12-07';
const good = (day) => ({ prepare: { horizon: '2027-02-04' }, check: { day, ok: true }, streams: ['se', 'm'] });
const wf = (l) => l.map((j) => j.workflow).sort();

test('Algiers day, weekday and minute', () => {
  assert.deepEqual(algiers(at(SUN, '23:30')), { day: MON, dow: 1, minute: 30 });
  assert.equal(algiers(at(SUN, '08:00')).minute, 9 * 60);
});

test('telegram only 06:00-21:59 Algiers', () => {
  assert.deepEqual(wf(dueDispatches(at(MON, '04:59'), good(MON))), []);
  assert.deepEqual(wf(dueDispatches(at(MON, '05:00'), good(MON))), ['telegram_daily.yml']);
  assert.deepEqual(wf(dueDispatches(at(MON, '20:59'), good(MON))), ['telegram_daily.yml']);
  assert.deepEqual(wf(dueDispatches(at(MON, '21:00'), good(MON))), []);
});

test('prepare: Sunday 04:00 always, other days only when the horizon is short (once an hour)', () => {
  assert.ok(wf(dueDispatches(at(SUN, '03:05'), good(SUN))).includes('daily5.yml'));
  assert.ok(!wf(dueDispatches(at(MON, '03:05'), good(MON))).includes('daily5.yml'));
  const short = { ...good(MON), prepare: { horizon: '2026-12-20' } };
  assert.ok(wf(dueDispatches(at(MON, '09:00'), short)).includes('daily5.yml'));
  assert.ok(!wf(dueDispatches(at(MON, '09:15'), short)).includes('daily5.yml')); // not every tick
  assert.ok(wf(dueDispatches(at(MON, '09:00'), null)).includes('daily5.yml')); // no status file yet
  assert.equal(dueDispatches(at(MON, '09:00'), null).find((j) => j.workflow === 'daily5.yml').inputs.dry_run, 'false');
});

test('daily check: 09:00-12:59 + 15:00, hourly, until it passed today', () => {
  const notYet = { ...good(MON), check: { day: SUN, ok: true } };
  assert.ok(wf(dueDispatches(at(MON, '08:00'), notYet)).includes('autopilot_check.yml')); // 09:00
  assert.ok(!wf(dueDispatches(at(MON, '08:15'), notYet)).includes('autopilot_check.yml'));
  assert.ok(wf(dueDispatches(at(MON, '11:00'), notYet)).includes('autopilot_check.yml')); // 12:00 retry
  assert.ok(!wf(dueDispatches(at(MON, '12:00'), notYet)).includes('autopilot_check.yml')); // 13:00 no
  assert.ok(wf(dueDispatches(at(MON, '14:00'), notYet)).includes('autopilot_check.yml')); // 15:00
  assert.ok(!wf(dueDispatches(at(MON, '08:00'), good(MON))).includes('autopilot_check.yml')); // passed
});

test('dispatch: no token = nothing called; github error never throws', async () => {
  globalThis.fetch = async () => { throw new Error('should not call'); };
  assert.equal((await dispatch({}, { workflow: 'x.yml' })).why, 'no token');
  globalThis.fetch = async () => new Response('', { status: 401 });
  assert.equal((await dispatch({ GH_DISPATCH_TOKEN: 't' }, { workflow: 'x.yml' })).why, 'github 401');
  const calls = [];
  globalThis.fetch = async (u, init) => { calls.push({ u: String(u), init }); return new Response(null, { status: 204 }); };
  assert.equal((await dispatch({ GH_DISPATCH_TOKEN: ' t\n' }, { workflow: 'daily5.yml', inputs: { dry_run: 'false' } })).started, true);
  assert.match(calls[0].u, /actions\/workflows\/daily5\.yml\/dispatches$/);
  assert.equal(calls[0].init.headers.authorization, 'Bearer t');
  assert.deepEqual(JSON.parse(calls[0].init.body), { ref: 'main', inputs: { dry_run: 'false' } });
});

test('problems: a healthy afternoon has none', () => {
  const facts = { status: good(MON), daily5: { se: 200, m: 200 }, telegram: { poll: true, card: true, solution: true },
    watch: { pushes_today: 40, pushes_7d_avg: 35, config: {} }, home: 401 };
  assert.deepEqual(findProblems(at(MON, '21:00'), facts), []);
});

test('problems: each broken thing, in plain English, at the right time', () => {
  const facts = { status: { prepare: { horizon: '2026-12-10' }, check: { day: SUN, ok: false, problems: ['m Daily 5 missing'] } },
    daily5: { se: 200, m: 404 }, telegram: { poll: false, card: false, solution: false },
    watch: { pushes_today: 0, pushes_7d_avg: 30, config: {} }, home: 500 };
  const keys = (t) => findProblems(at(MON, t), facts).map((p) => p.key).sort();
  assert.deepEqual(keys('08:00'), ['daily5_m', 'home_down', 'horizon_short']); // 09:00: no Telegram / check yet
  assert.deepEqual(keys('21:00'), ['check_failed', 'daily5_m', 'home_down', 'horizon_short', 'pushes_zero', 'tg_card', 'tg_poll']);
  const check = findProblems(at(MON, '21:00'), facts).find((p) => p.key === 'check_failed');
  assert.match(check.text, /m Daily 5 missing/);
  assert.equal(findProblems(at(MON, '10:00'), { status: null }).map((p) => p.key)[0], 'status_missing');
});

test('problems: Ramadan day (SQL 121 ramadan_today): no "no push today" alert at 21:00, pushes come after 22:00', () => {
  const facts = { status: good(MON), daily5: { se: 200, m: 200 }, telegram: { poll: true, card: true, solution: true },
    watch: { pushes_today: 0, pushes_7d_avg: 30, config: {}, ramadan_today: true }, home: 401 };
  assert.deepEqual(findProblems(at(MON, '22:00'), facts), []);
  facts.watch.ramadan_today = false;
  assert.deepEqual(findProblems(at(MON, '22:00'), facts).map((p) => p.key), ['pushes_zero']);
});

test('telegram record: old "session" counts as the card', () => {
  assert.deepEqual(telegramSentToday({ days: { [MON]: { session: {}, poll: {} } } }, MON), { poll: true, card: true, solution: false });
  assert.deepEqual(telegramSentToday(null, MON), { poll: false, card: false, solution: false });
});

test('circuit breaker: only the spiking kind is held and paused', () => {
  const batch = [...Array(5)].map(() => ({ kind: 'daily5' })).concat([{ kind: 'comeback' }, {}]);
  const r = circuitBreak(batch, { daily5: 3, default: 10 }, []);
  assert.deepEqual(r.pauseNow, ['daily5']);
  assert.equal(r.send.length, 2);
  assert.equal(r.skipped, 5);
  const again = circuitBreak(batch, { daily5: 100 }, ['comeback']); // already paused kind stays held
  assert.deepEqual(again.pauseNow, []);
  assert.equal(again.send.length, 5);
  assert.equal(circuitBreak(batch, null, null).send.length, 7); // no caps (113 not run): default 1000
});

test('alert: sent only the first time today, never without the secrets', async () => {
  const sent = [];
  globalThis.fetch = async (u, init) => { sent.push(JSON.parse(init.body)); return new Response('{}', { status: 200 }); };
  const env = { TELEGRAM_BOT_TOKEN: 'b', FOUNDER_CHAT_ID: '42' };
  let first = true;
  const rpc = async () => { const r = first; first = false; return r; };
  assert.equal(await alertOnce(env, rpc, 'k', 'Broken thing'), true);
  assert.equal(await alertOnce(env, rpc, 'k', 'Broken thing'), false);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].chat_id, '42');
  assert.match(sent[0].text, /Broken thing/);
  assert.equal(await alertOnce({}, async () => true, 'k2', 'x'), false); // no secrets: nothing
  assert.equal(await alertOnce(env, async () => { throw new Error('no 113'); }, 'k3', 'x'), false);
});

test('weekly summary text', () => {
  assert.match(summaryText({ problems_7d: 0, open_today: [], students_3plus_days: 12, students_any_day: 40, fixed_7d: 2 }),
    /All good ✅[\s\S]*12 students studied 3\+ days[\s\S]*2 problems fixed automatically/);
  assert.match(summaryText({ problems_7d: 1, open_today: ['Home down'] }), /Needs you: Home down/);
});

test('tick never throws, even with everything failing', async () => {
  globalThis.fetch = async () => { throw new Error('network down'); };
  const log = await autopilotTick({ GH_DISPATCH_TOKEN: 't' }, async () => { throw new Error('db'); }, at(MON, '09:00'));
  assert.ok(Array.isArray(log.dispatched));
  assert.ok(log.dispatched.every((d) => d.started === false));
});

test('horizon = the earliest last day over the streams', async () => {
  const { horizonOf } = await import('../autopilot.js');
  assert.equal(horizonOf([{ days: { '2027-01-30': [], '2027-01-29': [] } }, { days: { '2027-02-02': [] } }]), '2027-01-30');
  assert.equal(horizonOf([{ days: { '2027-01-30': [] } }, null]), null);
  assert.equal(horizonOf([]), null);
});

test('Night Battle job at 05:00 and 13:00 Algiers', () => {
  assert.deepEqual(wf(dueDispatches(at(MON, '04:00'), good(MON))), ['night_battle.yml']);
  assert.deepEqual(wf(dueDispatches(at(MON, '12:05'), good(MON))), ['night_battle.yml', 'telegram_daily.yml']);
  assert.deepEqual(wf(dueDispatches(at(MON, '12:20'), good(MON))), ['telegram_daily.yml']);
});

// SQL 133 (captcha OFF): guest sign-up spike alert
test('signupSpike: above max, above ratio x avg, quiet app, missing data', () => {
  const cfg = { max_hour: 1000, ratio: 5, min_hour: 30 };
  assert.match(signupSpike({ last_hour: 1001, avg_hour_7d: 900, cfg }), /1001 new guest accounts.*more than 1000/);
  assert.match(signupSpike({ last_hour: 60, avg_hour_7d: 10, cfg }), /5x the usual 10/);
  assert.equal(signupSpike({ last_hour: 40, avg_hour_7d: 10, cfg }), null); // 4x
  assert.equal(signupSpike({ last_hour: 20, avg_hour_7d: 1, cfg }), null);  // under min_hour: no noise
  assert.equal(signupSpike({ last_hour: 1000, avg_hour_7d: 300, cfg }), null);
  assert.equal(signupSpike(null), null);
  assert.match(signupSpike({ last_hour: 1200, avg_hour_7d: 0 }), /more than 1000/); // defaults without cfg
});

test('autopilotTick: spike alert once per Algiers hour, also at night; no SQL 133 = nothing', async () => {
  const calls = [];
  const rpc = async (_env, fn, args) => {
    calls.push([fn, args]);
    if (fn === 'autopilot_signup_state') return { last_hour: 2000, avg_hour_7d: 5, cfg: {} };
    if (fn === 'autopilot_alert_once') return true;
    return null;
  };
  const realFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response('{}', { status: 404 });
  try {
    const log = await autopilotTick({}, rpc, at(MON, '01:20')); // 02:20 Algiers, night
    assert.ok(log.problems.some((p) => p.key === 'signup_spike'));
    const keys = calls.filter(([f]) => f === 'autopilot_alert_once').map(([, a]) => a.p_key);
    assert.deepEqual(keys, ['signup_spike:2026-12-07T02']);
    const quiet = await autopilotTick({}, async (_e, fn) => { if (fn === 'autopilot_signup_state') throw new Error('no fn'); return null; }, at(MON, '01:20'));
    assert.ok(!quiet.problems.some((p) => p.key === 'signup_spike'));
    assert.equal(quiet.error, undefined);
  } finally {
    globalThis.fetch = realFetch;
  }
});

// ------------------------------------------------------------------ health check 19 Dec (advisor OK): fixes 4, 5, 6
test('alertOnce: Telegram refused -> the mark is given back (retry next run); no secrets -> no release', async () => {
  const { releaseAlert } = await import('../autopilot.js');
  const calls = [];
  const rpc = async (_e, fn, a) => { calls.push([fn, a.p_key]); return fn === 'autopilot_alert_once' ? true : null; };
  const env = { TELEGRAM_BOT_TOKEN: 'b', FOUNDER_CHAT_ID: '42' };
  globalThis.fetch = async () => new Response('{}', { status: 502 });
  assert.equal(await alertOnce(env, rpc, 'k', 'x'), false);
  assert.deepEqual(calls, [['autopilot_alert_once', 'k'], ['autopilot_alert_release', 'k']]);
  calls.length = 0;
  globalThis.fetch = async () => { throw new Error('network'); };
  assert.equal(await alertOnce(env, rpc, 'k', 'x'), false);
  assert.deepEqual(calls.map(([f]) => f), ['autopilot_alert_once', 'autopilot_alert_release']);
  calls.length = 0;
  assert.equal(await alertOnce({}, rpc, 'k', 'x'), false); // no secrets: nothing to retry
  assert.deepEqual(calls.map(([f]) => f), ['autopilot_alert_once']);
  // SQL 181 not run: the release fails quietly (old behaviour)
  await releaseAlert(env, async () => { throw new Error('404'); }, 'k');
});

test('dispatchProblem: github 4xx = alert (401 says token), network / 5xx / no token = quiet', async () => {
  const { dispatchProblem } = await import('../autopilot.js');
  assert.equal(dispatchProblem([{ workflow: 'a.yml', started: true }]), null);
  assert.equal(dispatchProblem([{ workflow: 'a.yml', started: false, why: 'network' }, { workflow: 'b.yml', started: false, why: 'github 502' }]), null);
  assert.equal(dispatchProblem([{ workflow: 'a.yml', started: false, why: 'no token' }]), null);
  const p = dispatchProblem([{ workflow: 'telegram_daily.yml', started: false, why: 'github 401' }]);
  assert.equal(p.key, 'dispatch_failed');
  assert.match(p.text, /telegram_daily\.yml.*401.*GH_DISPATCH_TOKEN has probably expired/);
  assert.match(dispatchProblem([{ workflow: 'x.yml', started: false, why: 'github 422' }]).text, /job file may be missing/);
});

test('autopilotTick: expired token -> one dispatch alert; heartbeat once an hour, never throws', async () => {
  const keys = [];
  const rpc = async (_e, fn, a) => { if (fn === 'autopilot_alert_once') { keys.push(a.p_key); return false; } return null; };
  const puts = [];
  const env = { GH_DISPATCH_TOKEN: 't', FILES: { put: async (k, v, o) => { puts.push([k, JSON.parse(v), o]); } } };
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (u) => new Response('{}', { status: String(u).includes('api.github.com') ? 401 : 404 });
  try {
    const log = await autopilotTick(env, rpc, at(MON, '11:00')); // 12:00 Algiers
    assert.ok(log.dispatched.some((d) => d.why === 'github 401'));
    assert.ok(keys.includes('dispatch_failed'));
    assert.equal(log.heartbeat, true);
    assert.equal(puts[0][0], 'v1/autopilot/heartbeat.json');
    assert.deepEqual(Object.keys(puts[0][1]).sort(), ['at', 'worker']);
    assert.equal(puts[0][2].httpMetadata.cacheControl, 'public, max-age=60');
    const later = await autopilotTick(env, rpc, at(MON, '11:15'));
    assert.equal(later.heartbeat, undefined); // not on every tick
    const broken = await autopilotTick({ FILES: { put: async () => { throw new Error('r2'); } } }, rpc, at(MON, '02:00'));
    assert.equal(broken.heartbeat, false);
    assert.equal(broken.error, undefined);
  } finally {
    globalThis.fetch = realFetch;
  }
});
