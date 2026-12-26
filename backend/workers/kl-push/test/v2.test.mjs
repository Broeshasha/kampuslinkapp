// Notifications V2 end to end in the Worker (fake Supabase, fake R2, real Outbox object with fake storage, fake FCM).
// mode off = today exactly; shadow = plan + log, only tests sent; on = v2 sends, push_batch not called.
import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import worker, { isQuarterTick } from '../worker.js';
import { PushOutbox } from '../outbox.js';
import { activeJson, parseConfig, latestFrom, _resetFeeds } from '../v2.js';
import { challengeFinished, cleanEvent } from '../events.js';
import { _resetGoogleToken } from '../fcm.js';
import { FakeStorage } from './fake_storage.mjs';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const U1 = '11111111-1111-4111-8111-111111111111';
const at = (iso) => ({ cron: '*/5 * * * *', scheduledTime: Date.parse(iso) });

function setup(mode, extra = {}) {
  _resetFeeds();
  _resetGoogleToken();
  const calls = [];
  const r2 = new Map(Object.entries({
    'v1/channels/index.json': JSON.stringify({ channels: [{ id: 'se-maths' }] }),
    'v1/channels/se-maths/feed.json': JSON.stringify({ posts: [{ at: '2026-12-13T13:00:00+01:00' }, { at: '2026-12-13T17:00:00+01:00' }] }),
  }));
  const puts = [];
  const FILES = { get: async (k) => (r2.has(k) ? { text: async () => r2.get(k) } : null), put: async (k, v) => { puts.push([k, v]); r2.set(k, v); } };
  const LIVE_PRIVATE = { get: async () => ({ text: async () => JSON.stringify({ games: [{ id: 'nb-1', starts_at: Date.parse('2026-12-13T20:30:00+01:00'), streams: ['se'] }] }) }) };
  const storage = new FakeStorage();
  const env = {
    SB_URL: 'https://sb.test', SUPABASE_SECRET_KEY: 'sb_secret_x', FILES, LIVE_PRIVATE,
    FCM_SA: JSON.stringify({ client_email: 'x@y', project_id: 'p', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) }),
  };
  const box = new PushOutbox({ storage }, env);
  env.OUTBOX = { idFromName: () => 'id', get: () => ({ fetch: (u, init) => box.fetch(new Request(u, init)) }) };
  const fetchImpl = async (url, init) => {
    const u = String(url);
    calls.push(u.replace('https://sb.test/rest/v1/', ''));
    const ok = (b) => new Response(b === undefined ? 'null' : JSON.stringify(b));
    if (u.includes('/rest/v1/app_config')) return ok([{ key: 'notif_v2', value: { mode, budget: 2 } }, { key: 'notif_v2_held', value: {} }]);
    if (u.endsWith('/rpc/push_test_due')) return ok({ ids: [] });
    if (u.endsWith('/rpc/push_batch')) return ok([]);
    if (u.endsWith('/rpc/notif_due')) {
      calls.push(`ctx:${init.body}`);
      return ok({ mode, sends: extra.due || [], counts: {} });
    }
    if (u.endsWith('/rpc/notif_broadcasts_active')) return ok(extra.active || []);
    if (u.endsWith('/rpc/notif_day_windows')) return ok({ day_type: 'school', ramadan: false, allowed: [[420, 480], [1070, 1320]], channels: [1025, 1140], night_from: 1320, study_default: 1170 });
    if (u.endsWith('/rpc/notif_plan_inputs')) return ok({ students: [{ u: U1, v3: true, stream: 'se', nb_sub: 'every', bell_channels: 1, days_inactive: 1, streak: 3 }] });
    if (u.endsWith('/rpc/notif_plan_commit')) { calls.push(`commit:${init.body}`); return ok({ ok: true }); }
    if (u.endsWith('/rpc/notif_report')) { calls.push(`report:${init.body}`); return ok({ ok: true }); }
    if (u.endsWith('/rpc/notif_event_commit')) return ok({ mode, sends: extra.event || [], ok: true });
    if (u.includes('/rpc/')) return ok(null); // autopilot RPCs etc.
    if (u.startsWith('https://oauth2')) return ok({ access_token: 'g', expires_in: 3600 });
    if (u.startsWith('https://fcm')) { calls.push(`fcm:${init.body}`); return ok({ name: 'm' }); }
    return new Response('{}', { status: 404 }); // CDN / GitHub / Telegram of the autopilot
  };
  globalThis.fetch = fetchImpl;
  box.deps = { fetch: fetchImpl, now: () => Date.parse(extra.now || '2026-12-13T18:00:00+01:00') };
  return { env, calls, box, storage, puts };
}
const dueSend = (o = {}) => ({ sid: 7, u: U1, kind: 'study', form: 'daily5', day: '2026-12-13', tokens: [{ t: 'TOK', lang: 'fr' }], ...o });
const settle = () => new Promise((r) => setTimeout(r, 50));

test('quarter ticks: the old jobs keep their 15-min rhythm on the */5 cron', () => {
  assert.equal(isQuarterTick(at('2026-12-13T17:00:00Z')), true);
  assert.equal(isQuarterTick(at('2026-12-13T17:05:00Z')), false);
  assert.equal(isQuarterTick(at('2026-12-13T17:45:00Z')), true);
  assert.equal(isQuarterTick({}), true);
});

test('mode off: today (push_batch on the quarter) + only the founder test rows of v2; no plan, no mirror', async () => {
  const w = setup('off', { due: [dueSend(), dueSend({ sid: 8, test: true })] });
  await worker.scheduled(at('2026-12-13T17:00:00Z'), w.env, {});
  await settle();
  assert.ok(w.calls.some((c) => c.endsWith('rpc/push_batch')));
  assert.deepEqual(w.calls.filter((c) => /rpc\/notif_/.test(c)).map((c) => c.split('rpc/')[1]), ['notif_due', 'notif_report']);
  const rep = JSON.parse(w.calls.find((c) => c.startsWith('report:')).slice(7));
  assert.deepEqual(rep.p_results.results.map((r) => [r.sid, r.status, r.reason]), [[7, 'held', 'mode_off']]);
  await w.box.alarm();
  const fcm = w.calls.filter((c) => c.startsWith('fcm:')).map((c) => JSON.parse(c.slice(4)).message);
  assert.deepEqual(fcm.map((m) => [m.data.sid, m.data.test]), [['8', '1']]);
  w.calls.length = 0;
  await worker.scheduled(at('2026-12-13T17:05:00Z'), w.env, {});
  await settle();
  assert.equal(w.calls.some((c) => c.endsWith('rpc/push_batch')), false); // the old jobs stay on 15 min
});

test('mode shadow: old push_batch still sends; v2 plans/logs, sends nothing (except founder tests)', async () => {
  // SQL ends shadow rows itself; a non-test row that still comes back is never sent (second lock: held)
  const w = setup('shadow', { due: [dueSend(), dueSend({ sid: 8, kind: 'test', form: 'study.daily5' })] });
  await worker.scheduled(at('2026-12-13T17:00:00Z'), w.env, {});
  await settle();
  assert.ok(w.calls.some((c) => c.endsWith('rpc/push_batch')));
  const rep = w.calls.find((c) => c.startsWith('report:'));
  assert.deepEqual(JSON.parse(rep.slice(7)).p_results.results.map((r) => [r.sid, r.status, r.reason]), [[7, 'held', 'shadow']]);
  const ctx = JSON.parse(w.calls.find((c) => c.startsWith('ctx:')).slice(4)).p_ctx;
  assert.deepEqual(ctx.channel_latest, { 'se-maths': '2026-12-13T16:00:00.000Z' });
  await w.box.alarm();
  const fcm = w.calls.filter((c) => c.startsWith('fcm:')).map((c) => JSON.parse(c.slice(4)).message);
  assert.equal(fcm.length, 1);
  assert.equal(fcm[0].data.test, '1');
});

test('mode on: push_batch NOT called; due sends go through the Outbox, reported after FCM', async () => {
  const w = setup('on', { due: [dueSend()] });
  await worker.scheduled(at('2026-12-13T17:00:00Z'), w.env, {});
  await settle();
  assert.equal(w.calls.some((c) => c.endsWith('rpc/push_batch')), false);
  assert.equal(w.calls.some((c) => c.startsWith('report:')), false); // not before sending
  await w.box.alarm();
  const m = JSON.parse(w.calls.find((c) => c.startsWith('fcm:')).slice(4)).message;
  assert.equal(m.android.notification.channel_id, 'study_v3');
  assert.equal(m.data.route, '/daily5');
  const rep = JSON.parse(w.calls.find((c) => c.startsWith('report:')).slice(7));
  assert.deepEqual(rep.p_results.results.map((r) => [r.sid, r.status]), [[7, 'sent']]);
});

test('06:30: the day is planned once (planner rules_v1 -> notif_plan_commit), with tonight\'s Night Battle', async () => {
  const w = setup('on');
  await worker.scheduled(at('2026-12-13T05:30:00Z'), w.env, {});
  await settle();
  const c = JSON.parse(w.calls.find((x) => x.startsWith('commit:')).slice(7));
  assert.equal(c.p_planner, 'rules_v1');
  assert.deepEqual(c.p_rows.rows.map((r) => `${r.kind}.${r.form || ''}`).sort(), ['channels.', 'nb.nb_before', 'nb.nb_start', 'study.streak']);
  w.calls.length = 0;
  await worker.scheduled(at('2026-12-13T05:35:00Z'), w.env, {});
  await settle();
  assert.equal(w.calls.some((x) => x.startsWith('commit:')), false); // not twice
});

test('broadcast mirror: v1/notif/active.json written only when it changes; no counts, no user data', async () => {
  // SQL 153 notif_broadcasts_active shape (+ two fields it never sends, to prove they would not leak)
  const active = [{ id: 'bc_42', title: { fr: 'Info' }, body: { fr: 'Bac blanc' }, route: '/daily5', audience: { streams: ['se'] },
    starts_at: '2026-12-13T16:00:00Z', ends_at: '2026-12-13T20:00:00Z', dismissible: true, confirmed_n: 900, created_by: U1 }];
  const w = setup('on', { active });
  await worker.scheduled(at('2026-12-13T17:00:00Z'), w.env, {});
  await worker.scheduled(at('2026-12-13T17:05:00Z'), w.env, {});
  await settle();
  const puts = w.puts.filter(([k]) => k === 'v1/notif/active.json'); // not the heartbeat, which follows the real clock
  assert.equal(puts.length, 1);
  const doc = JSON.parse(puts[0][1]);
  assert.equal(doc.broadcasts[0].id, 'bc_42');
  assert.ok(!puts[0][1].includes(U1) && !puts[0][1].includes('900'));
  assert.deepEqual(activeJson([{ ...active[0], ends_at: '2026-12-13T16:30:00Z' }], Date.parse('2026-12-13T17:00:00Z')).broadcasts, []);
});

test('config: missing = off, unknown mode = off (+ alert), latest channel post', () => {
  assert.equal(parseConfig([]).mode, 'off');
  assert.deepEqual([parseConfig([{ key: 'notif_v2', value: { mode: 'onn' } }]).mode, parseConfig([{ key: 'notif_v2', value: { mode: 'onn' } }]).bad], ['off', 'onn']);
  assert.deepEqual(latestFrom({ a: [1, 5, 9] }, 6), { a: new Date(5).toISOString() });
});

test('events: a friend finishing -> notif_event_commit -> Outbox (mode on); mode off or a bad event = nothing', async () => {
  const evt = { creator: U1, code: 'ABCD23', friend: 'calm_prism07', their: 8, mine: 7, n: 10, at: '2026-12-13T16:00:00Z' };
  assert.equal(cleanEvent({ ...evt, friend: 'a b' }), null);
  assert.equal(cleanEvent({ ...evt, their: 11 }), null);
  const off = setup('off');
  assert.deepEqual(await challengeFinished(off.env, evt, { fetch: globalThis.fetch }), { ok: true, mode: 'off' });
  assert.equal(off.calls.some((c) => c.endsWith('notif_event_commit')), false);
  const on = setup('on', { event: [{ sid: 9, u: U1, kind: 'challenge', form: 'single', ref: 'ABCD23', day: '2026-12-13',
    params: { friend: 'calm_prism07', their: 8, mine: 7, n: 10 }, tokens: [{ t: 'TOK', lang: 'en' }] }] });
  const r = await challengeFinished(on.env, evt, { fetch: globalThis.fetch, nowMs: Date.parse('2026-12-13T17:00:00Z') });
  assert.deepEqual(r, { ok: true, mode: 'on', sends: 1 });
  await on.box.alarm();
  const m = JSON.parse(on.calls.find((c) => c.startsWith('fcm:')).slice(4)).message;
  assert.equal(m.android.notification.visibility, 'PRIVATE');
  assert.match(m.notification.body, /calm_prism07/);
  assert.equal(m.data.route, '/c/ABCD23');
});

test('mode on: push_batch (and with it the SQL 129 Night Battle push) is NEVER called - quarter, :05, 00:10, and on a config read error', async () => {
  const w = setup('on');
  for (const t of ['2026-12-13T17:00:00Z', '2026-12-13T17:05:00Z', '2026-12-13T19:15:00Z', '2026-12-13T23:10:00Z']) {
    await worker.scheduled(at(t), w.env, {});
  }
  await settle();
  assert.equal(w.calls.some((c) => c.endsWith('rpc/push_batch')), false);
  // 00:10 Algiers: close yesterday + retention (config flag retention_worker defaults to calling it)
  assert.ok(w.calls.some((c) => c.endsWith('rpc/notif_close_day')));
  assert.ok(w.calls.some((c) => c.endsWith('rpc/notif_retention')));
  // Supabase config read fails -> the last mode seen ('on' in the Outbox) -> still no push_batch
  const f = globalThis.fetch;
  globalThis.fetch = async (url, init) => (String(url).includes('/rest/v1/app_config') ? new Response('down', { status: 503 }) : f(url, init));
  w.calls.length = 0;
  await worker.scheduled(at('2026-12-13T17:30:00Z'), w.env, {});
  await settle();
  assert.equal(w.calls.some((c) => c.endsWith('rpc/push_batch')), false);
});

test('comeback_q without a real number falls back to the comeback text; -1 study minute = none chosen', async () => {
  const { buildSend } = await import('../v2.js');
  const b = buildSend({ sid: 1, u: U1, kind: 'study', form: 'comeback_q', day: '2026-12-13', test: true, params: { streak: 0 }, tokens: [{ t: 'T', lang: 'en' }] }, Date.now());
  assert.match(b.send.variant, /^study\.comeback\./);
  const { studyMinute } = await import('../planner.js');
  assert.equal(studyMinute({ u: U1, study_minute: -1 }, '2026-12-13', { allowed: [[0, 1439]], night_from: 1320, day_type: 'school' }, null).source, 'default');
});

// health check 19 Dec (advisor OK): the 08:00 summary in every mode, retried when Telegram fails
function withSummary(w, { telegram = 200 } = {}) {
  const base = globalThis.fetch;
  const tg = [];
  const rel = [];
  const once = new Set();
  globalThis.fetch = async (url, init) => {
    const u = String(url);
    if (u.endsWith('/rpc/autopilot_alert_once')) {
      const k = JSON.parse(init.body).p_key;
      if (once.has(k)) return new Response('false');
      once.add(k); return new Response('true');
    }
    if (u.endsWith('/rpc/autopilot_alert_release')) { const k = JSON.parse(init.body).p_key; rel.push(k); once.delete(k); return new Response('null'); }
    if (u.endsWith('/rpc/notif_watch')) return new Response(JSON.stringify({ mode: 'off', by_kind: {}, tokens: { new_app: 3, old_app: 9 }, held: {} }));
    if (u.endsWith('/rpc/autopilot_watch_state')) return new Response(JSON.stringify({ pushes_7d_avg: 41.3, pushes_today: 2 }));
    if (u.startsWith('https://api.telegram.org')) { tg.push(JSON.parse(init.body).text); return new Response('{}', { status: telegram }); }
    return base(url, init);
  };
  w.env.TELEGRAM_BOT_TOKEN = 'b';
  w.env.FOUNDER_CHAT_ID = '42';
  return { tg, rel, set: (code) => { telegram = code; } };
}

test('08:00 summary in mode off: sent once, says V2 is OFF + old reminder numbers', async () => {
  const w = setup('off');
  const s = withSummary(w);
  await worker.scheduled(at('2026-12-14T07:00:00Z'), w.env, {}); // 08:00 Algiers
  await settle();
  const sum = s.tg.filter((t) => /Notifications - Yesterday/.test(t));
  assert.equal(sum.length, 1);
  assert.match(sum[0], /Notifications V2 is OFF; the old system sends\. old reminder pushes: about 41\.3 a day/);
  await worker.scheduled(at('2026-12-14T07:05:00Z'), w.env, {});
  await settle();
  assert.equal(s.tg.filter((t) => /Notifications - Yesterday/.test(t)).length, 1); // not twice
  assert.ok(!w.calls.slice(-30).some((c) => c.endsWith('rpc/notif_watch'))); // day remembered: no RPCs again
});

test('08:00 summary: Telegram fails -> mark released, sent at the next run', async () => {
  const w = setup('shadow');
  const s = withSummary(w, { telegram: 502 });
  await worker.scheduled(at('2026-12-14T07:00:00Z'), w.env, {});
  await settle();
  assert.ok(s.rel.includes('notif_summary:2026-12-14'));
  s.set(200);
  await worker.scheduled(at('2026-12-14T07:05:00Z'), w.env, {});
  await settle();
  const ok = s.tg.filter((t) => /Notifications - Yesterday/.test(t));
  assert.equal(ok.length, 2); // the failed try + the retry
  assert.match(ok[1], /SHADOW mode/);
});

test('08:00 summary in mode on: no mode line (text as before)', async () => {
  const w = setup('on');
  const s = withSummary(w);
  await worker.scheduled(at('2026-12-14T07:00:00Z'), w.env, {});
  await settle();
  const sum = s.tg.filter((t) => /Notifications - Yesterday/.test(t));
  assert.equal(sum.length, 1);
  assert.doesNotMatch(sum[0], /V2 is|old reminder/);
});
