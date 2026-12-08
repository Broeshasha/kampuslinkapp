// SQL 129 (server Night Battle reminder) + E (Ramadan combined channel push). node --test test/
//
// Evidence for the tap routing (8 Dec 2026):
//  - CURRENT app (lib/data/push/push_registration.dart pushTarget): kind 'nb' -> '/nb' (the Night Battle lobby);
//    kind 'channel' -> '/channels/<id>' only when data.channel matches ^[a-z0-9-]{2,40}$, else null = the app
//    just opens (Home, where «قنواتي» is). A combined push has no data.channel -> null -> Home.
//  - Production 1.4.0 (= main cb61b1d, docs/claude/ENGINEER_STATE.md "Play 1.4.0+13 = main cb61b1d"): `git grep
//    onMessageOpenedApp\|getInitialMessage cb61b1d -- lib` finds NOTHING; the only FirebaseMessaging uses are
//    getToken / onTokenRefresh / deleteToken (push_registration.dart). So a tap on ANY push opens the app's launcher
//    activity = Home, whatever the data. 1.4.0 never reads data.kind, so the new 'nb' fields cannot break it
//    (and 1.4.0 students cannot ask for the reminder: kl_nb_reminders is written only by the new app).
//  - A channel id the phone does not have yet (night_battle_v2 on a phone that never showed a Night Battle
//    notification) is not an error for FCM: Android shows it on the app's default channel.
import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import worker, { fcmMessage } from '../worker.js';

const noUndefined = (obj) => JSON.stringify(obj, (k, v) => {
  assert.notEqual(v, undefined, `undefined at ${k}`);
  if (typeof v === 'string') assert.ok(!v.includes('undefined'), `"undefined" text at ${k}: ${v}`);
  return v;
});

test('SQL 129: kind nb = high priority, night_battle_v2 channel, opens the lobby, 30 min life, own tag', () => {
  const m = fcmMessage('tok', { kind: 'nb', title: 'Night Battle à 20:30', body: 'Ça commence dans 15 minutes.', day: '2026-12-14', step: 0 }).message;
  assert.equal(m.android.priority, 'high');
  assert.equal(m.android.notification.channel_id, 'night_battle_v2');
  assert.equal(m.android.notification.notification_priority, 'PRIORITY_HIGH');
  assert.equal(m.android.notification.tag, 'kl_nb');
  assert.equal(m.android.ttl, '1800s');
  // the app: pushTarget({kind:'nb'}) == '/nb' (the lobby); source/day let it drop its own alarm for that night
  assert.deepEqual(m.data, { kind: 'nb', source: 'server', day: '2026-12-14' });
  assert.deepEqual(m.notification, { title: 'Night Battle à 20:30', body: 'Ça commence dans 15 minutes.' });
  noUndefined(m);
});

test('SQL 129: a founder test push is flagged test (every kind), nothing else changes', () => {
  const n = fcmMessage('tok', { kind: 'nb', title: 'Test: Night Battle at 20:30', body: 'b', day: '2026-12-14', test: true }).message;
  assert.deepEqual(n.data, { kind: 'nb', source: 'server', day: '2026-12-14', test: '1' });
  const d = fcmMessage('tok', { kind: 'daily5', title: 'Test: Fhemt', body: 'b', step: 0, test: true }).message;
  assert.deepEqual(d.data, { kind: 'daily5', test: '1' });
  assert.equal(d.android.notification.channel_id, 'study_reminders');
  assert.equal(d.android.notification.tag, 'kl_study');
});

test('SQL 129: every other kind is exactly as before', () => {
  for (const kind of ['comeback', 'daily5', 'streak_save']) {
    assert.deepEqual(fcmMessage('tok', { kind, title: 'T', body: 'B', step: 1 }).message, {
      token: 'tok',
      notification: { title: 'T', body: 'B' },
      data: { kind },
      android: { priority: 'high', ttl: '21600s',
        notification: { channel_id: 'study_reminders', icon: 'ic_stat_kampuslink', tag: 'kl_study' } },
    });
  }
  const c = fcmMessage('tok', { kind: 'channel', title: 'Fhemt', body: 'b', channel: 'mtm-physics', step: 0 }).message;
  assert.deepEqual(c.data, { kind: 'channel', channel: 'mtm-physics' });
  assert.equal(c.android.notification.tag, 'kl_ch_mtm-physics');
});

test('E: Ramadan combined channel push (channels list, no channel): no crash, no undefined, sane tag, opens Home', () => {
  const item = { tokens: ['t'], kind: 'channel', title: 'Fhemt', body: 'أسئلة جديدة في قنواتك: هل تعرف الإجابات؟',
    channels: ['m-maths', 'mtm-physics', 'se-maths'], step: 0 };
  const m = fcmMessage('tok', item).message;
  // data has no 'channel' -> current app pushTarget returns null (Home, «قنواتي»); 1.4.0 has no tap routing = Home
  assert.deepEqual(m.data, { kind: 'channel' });
  assert.equal(m.android.notification.tag, 'kl_ch_multi'); // was "kl_ch_undefined" before
  assert.equal(m.android.notification.channel_id, 'study_reminders');
  noUndefined(m);
  // every FCM data value must be a string (FCM refuses other types)
  for (const v of Object.values(m.data)) assert.equal(typeof v, 'string');
});

// ---------------------------------------------------------------- a whole cron run, fake Supabase + fake Firebase
const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const env = {
  SB_URL: 'https://sb.test',
  SB_SECRET: 'sb_secret_x',
  FCM_SA: JSON.stringify({ client_email: 'x@y', project_id: 'p', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) }),
};

test('cron run: an nb reminder and a Ramadan combined channel push both go out (2 sends, no failure)', async () => {
  await new Promise((r) => setTimeout(r, 200)); // earlier files' background autopilot runs finish first
  const sends = [];
  globalThis.fetch = async (url, init) => {
    const u = String(url);
    const ok = (b, s = 200) => new Response(b === null ? null : JSON.stringify(b), { status: s });
    if (u.endsWith('/rpc/push_test_due')) return ok({ ids: [] });
    if (u.endsWith('/rpc/push_batch')) {
      return ok([
        { tokens: ['T-nb'], title: 'سهرة المنافسة على الساعة 20:30', body: 'تبدأ بعد 15 دقيقة. انضمّ إن أردت.', kind: 'nb', day: '2026-12-14', step: 0 },
        { tokens: ['T-ch'], title: 'Fhemt', body: 'Nouvelles questions dans tes chaînes', kind: 'channel', channels: ['se-maths', 'se-svt'], step: 0 },
      ]);
    }
    if (u.endsWith('/rpc/autopilot_watch_state')) return ok({ config: {} });
    if (u.startsWith('https://oauth2.googleapis.com')) return ok({ access_token: 'g', expires_in: 3600 });
    if (u.startsWith('https://fcm.googleapis.com')) { sends.push(JSON.parse(init.body)); return ok({ name: 'm' }); }
    return ok(null, 404); // autopilot side calls: not part of this test
  };
  await worker.scheduled({}, env, { waitUntil: () => {} });
  assert.equal(sends.length, 2);
  const nb = sends.find((s) => s.message.token === 'T-nb').message;
  assert.equal(nb.android.notification.channel_id, 'night_battle_v2');
  assert.equal(nb.data.kind, 'nb');
  const ch = sends.find((s) => s.message.token === 'T-ch').message;
  assert.deepEqual(ch.data, { kind: 'channel' });
  assert.equal(ch.android.notification.tag, 'kl_ch_multi');
  for (const s of sends) noUndefined(s);
});
