// cd eagle; npm test   (= node --test "test/*.test.js", no packages needed)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as L from '../logic.js';
import { demoSystem, demoCdn, demoDays } from './fixture.js';

test('"<10" is shown exactly as "<10", never as a number', () => {
  assert.equal(L.countText('<10'), '<10');
  assert.equal(L.countValue('<10'), null); // a chart draws a stub, not a height
  assert.equal(L.countText(1234567), '1 234 567');
  assert.equal(L.countText(0), '0');
  assert.equal(L.countText(null), '—');
  assert.equal(L.countText(undefined), '—');
});

test('sums with "<10" become "at least" (+)', () => {
  assert.equal(L.sumText([10, '<10', 5]), '16+');
  assert.equal(L.sumText([10, 5]), '15');
  assert.equal(L.sumText(['<10', '<10']), '2+');
  assert.equal(L.sumText([]), '0');
});

test('percent + trend', () => {
  assert.equal(L.pctText(42.7), '42.7%');
  assert.equal(L.pctText(40), '40%');
  assert.equal(L.pctText(null), '—');
  assert.equal(L.trendOf(1), 'up');
  assert.equal(L.trendOf(-1), 'down');
  assert.equal(L.trendOf(0), 'same');
  assert.equal(L.trendOf(null), 'none');
});

test('login gate: no session -> login; not_admin -> not_admin; network -> error; ok -> ok', () => {
  assert.equal(L.gateState(null, null), 'login');
  assert.equal(L.gateState({ user: {} }, null), 'checking');
  assert.equal(L.gateState({ user: {} }, { error: { message: 'not_admin', code: '42501' } }), 'not_admin');
  assert.equal(L.gateState({ user: {} }, { error: { message: 'permission denied for function god_today', code: '42501' } }), 'not_admin');
  assert.equal(L.gateState({ user: {} }, { error: { message: 'network' } }), 'error');
  assert.equal(L.gateState({ user: {} }, { data: { ok: true } }), 'ok');
  assert.equal(L.gateState({ user: {} }, { data: { ok: false } }), 'error');
});

test('YES sheet: danger switches need exactly YES; same value never allowed', () => {
  assert.equal(L.canConfirmSwitch({ danger: true, typed: '', from: 'off', to: 'on' }), false);
  assert.equal(L.canConfirmSwitch({ danger: true, typed: 'yes', from: 'off', to: 'on' }), false);
  assert.equal(L.canConfirmSwitch({ danger: true, typed: ' YES ', from: 'off', to: 'on' }), true);
  assert.equal(L.canConfirmSwitch({ danger: true, typed: 'YES', from: 'on', to: 'on' }), false);
  assert.equal(L.canConfirmSwitch({ danger: false, typed: '', from: 'shadow', to: 'rules_v1' }), true);
  assert.equal(L.canConfirmSwitch({ danger: false, typed: '', from: 0, to: null }), false);
  assert.equal(L.canConfirmSwitch({ danger: true, typed: 'YES', from: 0, to: 0 }), false);
  for (const k of ['content_v2_percent', 'brain_mode', 'notif_v2_mode']) assert.ok(L.DANGER_SWITCHES.has(k), k);
  assert.ok(!L.KNOWN_SWITCHES.includes('videos'), 'videos is never settable here');
  assert.equal(L.switchErrorText('type_yes'), 'Type YES (capital letters) to confirm.');
});

test('system checks: demo is all green/grey; offline CDN = grey, never red', () => {
  const now = new Date();
  const ok = L.systemChecks(demoSystem(), demoCdn(), now);
  assert.equal(L.worst(ok.map((c) => c.level)), 'green');
  const off = L.systemChecks(demoSystem(), { readOk: false }, now);
  assert.equal(off.find((c) => c.key === 'heartbeat').level, 'grey');
  assert.ok(!off.some((c) => c.level === 'red'));
  const full = L.systemChecks({ ...demoSystem(), db_bytes: 460 * 1024 * 1024 }, demoCdn(), now);
  assert.equal(full.find((c) => c.key === 'db').level, 'red');
});

test('daily rows: newest first, play installs, series oldest first', () => {
  const g = L.parseDays(demoDays());
  assert.equal(g.days.length, 30);
  assert.ok(g.days[0].day > g.days[1].day);
  assert.equal(L.playInstalls(g)[0].n, 1240);
  const s = L.series(g, (d) => d.data.signups, 7);
  assert.equal(s.length, 7);
  assert.ok(s[0].day < s[6].day);
  assert.ok(L.latestSnapshot(g).retention.length === 3);
  assert.equal(L.sumApp(g, 'placement'), '7+');
});

test('decision line + options', () => {
  assert.deepEqual(L.parseOptions(' a \n\nb\nc\nd'), ['a', 'b', 'c']);
  assert.match(L.decisionLine({ week: '2026-12-14', source: 'ai', options: ['Sunday', 'Monday'], choice: 1, why: 'x' }), /chose "Monday"/);
});
