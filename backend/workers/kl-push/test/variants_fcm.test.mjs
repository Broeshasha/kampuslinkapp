// Notifications V2: variants.json deploy checks + FCM payloads per kind (section 8). node --test test/
import test from 'node:test';
import assert from 'node:assert/strict';
import { CATALOG, validateCatalog, subjectsText, routeOf, pickTexts, LANGS } from '../variants.js';
import { fcmV3Message, fcmLegacyMessage, realKindForm, isTemporary, studyTtl } from '../fcm.js';
import { buildSend, expiryOf } from '../v2.js';

const noUndefined = (obj) => JSON.stringify(obj, (k, v) => {
  assert.notEqual(v, undefined, `undefined at ${k}`);
  if (typeof v === 'string') assert.ok(!v.includes('undefined') && !v.includes('{'), `bad text at ${k}: ${v}`);
  return v;
});

test('variants.json passes the deploy checks (>= 3 per form, ar/fr/en, no {name}, lengths, NEEDS NATIVE CHECK)', () => {
  assert.deepEqual(validateCatalog(), []);
});

test('deploy checks reject {name}, a missing language, < 3 variants, unknown placeholders', () => {
  const one = CATALOG.variants.find((v) => v.id === 'study.daily5.01');
  const doc = (vs) => ({ ...CATALOG, variants: vs });
  const others = CATALOG.variants.filter((v) => !(v.kind === 'study' && v.form === 'daily5'));
  const bad = (v) => validateCatalog(doc([...others, v, { ...one, id: 'study.daily5.02' }, { ...one, id: 'study.daily5.03' }]));
  assert.ok(bad({ ...one, b: { ...one.b, en: 'Hi {name}' } }).some((p) => p.includes('{name}')));
  assert.ok(bad({ ...one, b: { ar: one.b.ar, en: one.b.en } }).some((p) => p.includes('missing b.fr')));
  assert.ok(bad({ ...one, b: { ...one.b, en: 'x {wilaya}' } }).some((p) => p.includes('unknown placeholder')));
  assert.ok(bad({ ...one, native: {} }).some((p) => p.includes('NEEDS NATIVE CHECK')));
  assert.ok(validateCatalog(doc([...others, one])).some((p) => p.includes('only 1 variants')));
});

test('wording for minors: no guilt / fear / lost-streak / urgency words (en)', () => {
  for (const v of CATALOG.variants) {
    const t = `${v.t.en} ${v.b.en}`.toLowerCase();
    for (const w of ['lose', 'lost', 'miss out', 'hurry', 'last chance', 'disappoint', 'only you', 'don\'t break', '!!']) {
      assert.ok(!t.includes(w), `${v.id}: "${w}"`);
    }
  }
});

test('subjects joined per language', () => {
  assert.equal(subjectsText(['se-maths', 'se-physics'], 'en'), 'Maths and Physics');
  assert.equal(subjectsText(['se-maths', 'se-physics'], 'fr'), 'Maths et Physique');
  assert.equal(subjectsText(['se-maths', 'se-physics'], 'ar'), 'الرياضيات والعلوم الفيزيائية');
  assert.equal(subjectsText(['m-maths'], 'en'), 'Maths');
});

const base = { sid: 123456, u: '11111111-1111-4111-8111-111111111111', day: '2026-12-13' };
const NOW = Date.parse('2026-12-13T17:00:00Z');

test('payload per kind: channel id *_v3, priority, ttl, collapse key / tag, route, visibility', () => {
  const cases = [
    [{ kind: 'study', form: 'daily5' }, 'study_v3', 'high', '18000s', 'fh_study', '/daily5', 'PUBLIC'],
    [{ kind: 'study', form: 'streak', params: { streak: 4 } }, 'study_v3', 'high', '18000s', 'fh_study', '/daily5', 'PUBLIC'],
    [{ kind: 'study', form: 'comeback' }, 'study_v3', 'high', '18000s', 'fh_study', '/daily5', 'PUBLIC'],
    [{ kind: 'study', form: 'comeback_q', params: { n_wrong: 7, question_id: 99 } }, 'study_v3', 'high', '18000s', 'fh_study', '/question/99', 'PUBLIC'],
    [{ kind: 'channels', params: { channels: ['se-maths'] } }, 'channels_v3', 'normal', '3600s', 'fh_channels', '/channels/se-maths', 'PUBLIC'],
    [{ kind: 'channels', params: { channels: ['se-maths', 'se-svt'] } }, 'channels_v3', 'normal', '3600s', 'fh_channels', '/channels', 'PUBLIC'],
    [{ kind: 'nb', form: 'nb_start' }, 'night_battle_v3', 'high', '300s', 'fh_nb', '/nb', 'PUBLIC'],
    [{ kind: 'challenge', form: 'single', ref: 'ABCD23', params: { friend: 'calm_prism07', their: 8, mine: 7, n: 10 } }, 'challenges_v3', 'high', '3600s', 'fh_chal_ABCD23', '/c/ABCD23', 'PRIVATE'],
    [{ kind: 'challenge', form: 'group', ref: 'ABCD23', params: { count: 2, code: 'XYZW34' } }, 'challenges_v3', 'high', '3600s', 'fh_chal_more', '/c/XYZW34', 'PRIVATE'],
    [{ kind: 'broadcast', ref: '42', bc: { title: { en: 'News' }, body: { en: 'Mock bac tonight' }, route: '/daily5', ends_at: '2026-12-13T17:30:00Z' } }, 'announcements_v3', 'normal', '1800s', 'fh_bc_42', '/daily5', 'PUBLIC'],
  ];
  for (const [s, ch, prio, ttl, tag, route, vis] of cases) {
    const send = { ...base, ...s };
    const p = pickTexts(send, ['en']);
    assert.ok(p, `${s.kind}.${s.form}: no text`);
    const m = fcmV3Message('tok', send, p.texts.en, p.variant_id, NOW).message;
    const a = m.android;
    assert.equal(a.notification.channel_id, ch, s.kind);
    assert.equal(a.priority, prio, s.kind);
    assert.equal(a.ttl, ttl, `${s.kind} ${s.form}`);
    assert.equal(a.collapse_key, tag);
    assert.equal(a.notification.tag, tag);
    assert.equal(a.notification.visibility, vis);
    assert.equal(a.notification.sound, 'fhemt_chime');
    assert.equal(m.data.route, route);
    assert.equal(m.data.v, '3');
    assert.equal(m.data.sid, '123456');
    for (const v of Object.values(m.data)) assert.equal(typeof v, 'string');
    noUndefined(m);
  }
});

test('nb_before lives until the start; test pushes: Test prefix, 600 s, fh_test, data.test=1, real channel', () => {
  const send = { ...base, kind: 'nb', form: 'nb_before', params: { start: '20:30' }, exact_at: '2026-12-13T19:20:00Z' };
  const p = pickTexts(send, ['fr']);
  assert.match(p.texts.fr.title, /Night Battle à 20:30/);
  const m = fcmV3Message('tok', send, p.texts.fr, p.variant_id, Date.parse('2026-12-13T19:20:00Z')).message;
  assert.equal(m.android.ttl, '600s');
  const t = { ...base, kind: 'test', form: 'channels.multi', params: { channels: ['se-maths', 'se-physics'] } };
  assert.deepEqual(realKindForm(t), { kind: 'channels', form: 'multi', test: true });
  const b = buildSend({ ...t, tokens: [{ t: 'T1', lang: 'en' }] }, NOW);
  const tm = b.send.items[0].msg.message;
  assert.equal(tm.android.notification.channel_id, 'channels_v3');
  assert.equal(tm.android.ttl, '600s');
  assert.equal(tm.android.notification.tag, 'fh_test');
  assert.equal(tm.data.test, '1');
  assert.match(tm.notification.title, /^Test: /);
});

test('daily reminder: lives until 23:00 Algiers (at least 1 h), every form opens the Daily 5 (or its question)', () => {
  assert.equal(studyTtl(Date.parse('2026-12-24T17:30:00Z')), 4.5 * 3600); // 18:30 -> 23:00
  assert.equal(studyTtl(Date.parse('2026-12-24T21:30:00Z')), 3600);       // 22:30 -> 1 h
  assert.equal(studyTtl(Date.parse('2026-12-24T23:30:00Z')), 22.5 * 3600); // 00:30 Algiers -> 23:00 the same day
  const due = Date.parse('2026-12-24T17:30:00Z');
  assert.equal(expiryOf({ kind: 'study', form: 'regular', ttl_s: 3600 }, due), Date.parse('2026-12-24T22:00:00Z'));
  for (const form of ['daily5', 'streak', 'regular', 'comeback', 'fresh_start']) assert.equal(routeOf({ kind: 'study', form }), '/daily5');
});

test('legacy 1.4.0 token: comeback only, exactly today\'s format; other kinds never reach it', () => {
  const send = { ...base, kind: 'study', form: 'comeback' };
  const p = pickTexts(send, ['ar']);
  const m = fcmLegacyMessage('tok', send, p.texts.ar, NOW).message;
  assert.deepEqual(m.data, { kind: 'comeback' });
  assert.deepEqual(m.android, { priority: 'high', ttl: '18000s', notification: { channel_id: 'study_reminders', icon: 'ic_stat_kampuslink', tag: 'kl_study' } });
  assert.equal(fcmLegacyMessage('tok', { ...base, kind: 'study', form: 'daily5' }, p.texts.ar), null);
  assert.equal(fcmLegacyMessage('tok', { ...base, kind: 'channels' }, p.texts.ar), null);
  const b = buildSend({ ...base, kind: 'channels', params: { channels: ['se-maths'] }, tokens: [{ t: 'OLD', legacy: true, lang: 'ar' }] }, NOW);
  assert.equal(b.result.reason, 'legacy_kind');
});

test('buildSend: language per token, notif_perm=false never used, no name anywhere', () => {
  const send = { ...base, kind: 'study', form: 'daily5', lang: 'ar',
    tokens: [{ t: 'A', lang: 'fr' }, { t: 'B', lang: 'en' }, { t: 'C', lang: 'ar', perm: false }, { t: 'D', legacy: true, lang: 'ar' }] };
  const b = buildSend(send, NOW);
  assert.deepEqual(b.send.items.map((i) => i.token), ['A', 'B']); // D legacy: daily5 is not for 1.4.0
  const [fr, en] = b.send.items.map((i) => i.msg.message.notification.body);
  assert.notEqual(fr, en);
  assert.equal(b.send.items[0].msg.message.data.var, b.send.items[1].msg.message.data.var); // same variant id
  assert.equal(buildSend({ ...send, tokens: [{ t: 'C', perm: false }] }, NOW).result.reason, 'no_token');
  for (const l of LANGS) assert.ok(!JSON.stringify(pickTexts(send, [l])).includes('{name}'));
});

test('temporary FCM errors retried; others not', () => {
  for (const s of [429, 500, 503]) assert.equal(isTemporary(s), true);
  assert.equal(isTemporary(400, '{"status":"INVALID_ARGUMENT"}'), false);
  assert.equal(isTemporary(200, '"UNAVAILABLE"'), true);
  assert.equal(routeOf({ kind: 'broadcast', params: { route: 'https://evil' } }), '/home');
});
