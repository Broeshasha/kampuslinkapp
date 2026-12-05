import test from 'node:test';
import assert from 'node:assert/strict';
import { weekOf, moveCounts, makeGroups, settleGroup, seasonReset, DIVS, divIndex, higher } from '../src/league.js';

test('week starts Monday 00:00 Algiers (= Sunday 23:00 UTC)', () => {
  const sunLate = Date.UTC(2026, 11, 6, 22, 59); // Sun 6 Dec 23:59 Algiers
  const monEarly = Date.UTC(2026, 11, 6, 23, 0); // Mon 7 Dec 00:00 Algiers
  assert.equal(weekOf(sunLate).id, '2026-11-30');
  assert.equal(weekOf(monEarly).id, '2026-12-07');
  assert.equal(weekOf(monEarly).start, monEarly);
});

test('move counts: full group 7/5, small groups by %', () => {
  assert.deepEqual(moveCounts(30), { up: 7, down: 5 });
  assert.deepEqual(moveCounts(12), { up: 3, down: 2 });
  assert.deepEqual(moveCounts(10), { up: 3, down: 2 });
  assert.deepEqual(moveCounts(6), { up: 2, down: 0 });
});

test('groups: <= 30, even sizes, tiny division merged below', () => {
  const ps = [];
  for (let i = 0; i < 61; i++) ps.push({ uid: `b${i}`, div: 'bronze' });
  for (let i = 0; i < 4; i++) ps.push({ uid: `s${i}`, div: 'silver' });
  const g = makeGroups(ps, () => 0.5);
  assert.equal(g.length, 3);
  assert.deepEqual(g.map((x) => x.members.length).sort(), [21, 22, 22]);
  assert.equal(g.reduce((s, x) => s + x.members.length, 0), 65);
});

test('settle: promotion, demotion only if played, bronze never demotes, legend caps', () => {
  const rows = [];
  for (let i = 0; i < 30; i++) rows.push({ uid: `u${i}`, div: 'silver', pts: 300 - i, correct: 0, ms: 0, games: i === 29 ? 0 : 1 });
  const s = settleGroup(rows);
  assert.equal(s.filter((r) => r.move === 1).length, 7);
  assert.equal(s.filter((r) => r.move === -1).length, 4); // u29 played 0 games -> stays
  assert.equal(s.find((r) => r.uid === 'u0').newDiv, 'gold');
  const bronze = settleGroup(rows.map((r) => ({ ...r, div: 'bronze' })));
  assert.equal(bronze.filter((r) => r.move === -1).length, 0);
  const legend = settleGroup(rows.map((r) => ({ ...r, div: 'legend' })));
  assert.equal(legend.filter((r) => r.move === 1).length, 0);
  assert.equal(legend.find((r) => r.uid === 'u25').newDiv, 'diamond');
});

test('ties: more correct, then less time', () => {
  const s = settleGroup([
    { uid: 'a', div: 'gold', pts: 100, correct: 5, ms: 900, games: 1 },
    { uid: 'b', div: 'gold', pts: 100, correct: 6, ms: 999, games: 1 },
    { uid: 'c', div: 'gold', pts: 100, correct: 5, ms: 100, games: 1 },
  ]);
  assert.deepEqual(s.map((r) => r.uid), ['b', 'c', 'a']);
});

test('season reset -1, bronze stays; legend reachable in 4 promotions', () => {
  assert.equal(seasonReset('gold'), 'silver');
  assert.equal(seasonReset('bronze'), 'bronze');
  assert.equal(DIVS.length - 1, 4);
});

test('founder 5 Dec: exactly 5 divisions; old platinum counts as gold', () => {
  assert.deepEqual(DIVS, ['bronze', 'silver', 'gold', 'diamond', 'legend']);
  assert.equal(divIndex('platinum'), DIVS.indexOf('gold'));
  assert.equal(seasonReset('platinum'), 'silver');
  assert.equal(higher('platinum', 'silver'), 'platinum');
  assert.equal(divIndex('nonsense'), 0);
});
