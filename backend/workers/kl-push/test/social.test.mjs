// Social alerts: texts, message shape, the 5-min step and the night job.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SOCIAL_TEXTS, buildSocialSend, socialStep, buddyNight, socialText, hiddenAlerts } from '../social.js';
import { reportArgs } from '../outbox.js';
import worker, { CLOSE_CRON } from '../worker.js';

const NOW = Date.parse('2026-12-24T19:05:00Z');
const send = (x = {}) => ({ sid: 7, u: '00000000-0000-0000-0000-000000000001', kind: 'buddy_nudge', form: 'nudge', day: '2026-12-24',
  lang: 'fr', tokens: [{ t: 'tok-aaaaaaaaaaaaaaaaaaaa', legacy: false, lang: 'ar' }, { t: 'tok-bbbbbbbbbbbbbbbbbbbb', legacy: false, lang: null }], ...x });

test('every text exists in 3 languages, short, no placeholder', () => {
  for (const [k, t] of Object.entries(SOCIAL_TEXTS)) for (const l of ['ar', 'fr', 'en']) {
    const one = t.b1 ? [t.b[l].replace('{n}', '3'), t.b1[l]] : [t.b[l]];
    for (const x of one) assert.ok(x && x.length <= 140 && !/[{}]/.test(x), `${k}.${l}`);
  }
  assert.equal(SOCIAL_TEXTS.buddy_reminder_20h.b.fr, "Ton buddy a révisé aujourd'hui. Une petite session ?"); // founder's words
});

test('message: channel social_v3, route /buddies, phone language, nothing about a person', () => {
  const { send: s } = buildSocialSend(send(), NOW);
  assert.equal(s.items.length, 2);
  const [a, b] = s.items.map((i) => i.msg.message);
  assert.equal(a.notification.title, 'فهمت');
  assert.equal(b.notification.body, "Ton buddy t'attend");
  assert.equal(b.android.notification.channel_id, 'social_v3');
  assert.equal(b.android.notification.visibility, 'PRIVATE');
  assert.equal(b.data.route, '/buddies');
  assert.ok(Object.values(b.data).every((v) => typeof v === 'string'));
  assert.ok(!JSON.stringify(b).includes('00000000-0000'));
  assert.equal(s.exp_ms - NOW, 3600_000);
});

test('old-app phones and unknown kinds are never sent to', () => {
  assert.equal(buildSocialSend(send({ tokens: [{ t: 'tok-cccccccccccccccccccc', legacy: true }] }), NOW).result.reason, 'no_token');
  assert.equal(buildSocialSend(send({ kind: 'study' }), NOW).result.reason, 'no_variant');
});

test('bundled alerts: a number, one student = singular, no number = not sent', () => {
  assert.equal(socialText({ kind: 'note_reaction', params: { n: 3 } }, 'fr'), '3 élèves ont réagi à ta note');
  assert.equal(socialText({ kind: 'note_reaction', params: { n: 1 } }, 'fr'), 'Un élève a réagi à ta note');
  assert.equal(socialText({ kind: 'desk_reaction', params: { n: 3 } }, 'fr'), '3 élèves ont réagi à ton bureau');
  assert.equal(socialText({ kind: 'new_followers', params: { n: 2 } }, 'fr'), '2 nouveaux abonnés');
  assert.equal(buildSocialSend(send({ kind: 'note_reaction', params: null }), NOW).result.reason, 'no_variant');
  assert.equal(buildSocialSend(send({ kind: 'note_reaction', params: { n: 2 } }), NOW).send.items[0].msg.message.data.route, '/notes/mine');
});

test('hidden photo: one Telegram line, text and link only; tried again when Telegram fails; quiet with nothing', async () => {
  const run = async (alerts, tg) => {
    const calls = []; let text = null;
    const out = await hiddenAlerts({}, async (_e, name, body) => { calls.push([name, body]); return name === 'social_alerts_due' ? { alerts } : 1; }, async (_e, t) => { text = t; return tg; });
    return { out, calls, text };
  };
  const a = await run([{ id: 4, kind: 'note', reports: 3 }, { id: 5, kind: 'desk', reports: 3 }], true);
  assert.deepEqual(a.out, { alerts: 2, sent: true });
  assert.match(a.text, /^1 note \+ 1 desk photo hidden after 3 reports/);
  assert.ok(a.text.includes('/founder/god/reports') && !/[0-9a-f]{8}-/.test(a.text) && !a.text.includes('.jpg'));
  assert.deepEqual(a.calls[1], ['social_alert_done', { p_ids: [4, 5], p_ok: true }]);
  assert.equal((await run([{ id: 4, kind: 'note' }], false)).calls[1][1].p_ok, false);
  assert.equal((await run([], true)).calls.length, 1);
});

test('step: hands over to the Outbox, reports what it cannot send', async () => {
  const calls = [];
  const rpc = async (_e, name, body) => { calls.push([name, body]); return name === 'social_due' ? { mode: 'on', sends: [send(), send({ sid: 8, tokens: [] })] } : { ok: true }; };
  let handed = null;
  const r = await socialStep({}, rpc, { enqueue: async (s) => { handed = s; } }, { cfg: {}, paused: {} }, NOW, reportArgs);
  assert.deepEqual(r, { due: 2, handed: 1 });
  assert.equal(handed[0].sid, 7);
  assert.equal(calls[1][1].p_results.results[0].sid, 8);
});

test('night job: pages until done, quiet before the SQL, never throws', async () => {
  let n = 0;
  assert.deepEqual(await buddyNight({}, async () => ({ ok: true, pairs: 500, more: ++n < 3 })), { pairs: 1500 });
  assert.equal((await buddyNight({}, async () => { throw new Error('buddy_nightly 404 {}'); })).skipped, 'sql not installed');
  assert.ok((await buddyNight({}, async () => { throw new Error('buddy_nightly 500 x'); })).error);
});

test('00:10 run: the flames run after the streak close, also when the streak close fails', async () => {
  const real = globalThis.fetch;
  for (const broken of [false, true]) {
    const names = [];
    globalThis.fetch = async (url) => {
      const name = String(url).split('/').pop();
      names.push(name);
      if (name === 'streak_close_day' && broken) return new Response('x', { status: 500 });
      return Response.json({ ok: true, pairs: 0, more: false });
    };
    const run = worker.scheduled({ cron: CLOSE_CRON }, { SB_URL: 'https://x.test', SUPABASE_SECRET_KEY: 'test' });
    if (broken) await assert.rejects(run); else await run;
    assert.deepEqual(names, ['streak_close_day', 'buddy_nightly']);
  }
  globalThis.fetch = real;
});

test('a reported student: one line, a number, no name', async () => {
  let text = '';
  const out = await hiddenAlerts({}, async (_e, name) => (name === 'social_alerts_due' ? { alerts: [{ id: 1, kind: 'user', reports: 3 }] } : 1), async (_e, t) => { text = t; return true; });
  assert.equal(out.sent, true);
  assert.match(text, /^1 student was reported by 3 others\. Nothing is hidden by itself\. Please check/);
  assert.doesNotMatch(text, /note|desk/);
});
