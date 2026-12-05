// node --test test/
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  points, readMs, assignRanks, wilayaBattle, betterThanPct, divisionGamePoints, buildTimeline,
} from '../src/scoring.js';

test('points: wrong = 0, never negative', () => {
  assert.equal(points({ correct: false, mult: 3, ansMs: 10000, elapsedMs: 0, streakBefore: 5 }), 0);
});
test('points: speed bonus linear, max +50%', () => {
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 0, streakBefore: 0 }), 150);
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 10000, streakBefore: 0 }), 100);
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 5000, streakBefore: 0 }), 125);
});
test('points: round multiplier and streak (+20% from 3rd, max +60%)', () => {
  assert.equal(points({ correct: true, mult: 2, ansMs: 10000, elapsedMs: 10000, streakBefore: 0 }), 200);
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 10000, streakBefore: 2 }), 120);
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 10000, streakBefore: 3 }), 140);
  assert.equal(points({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 10000, streakBefore: 9 }), 160);
  assert.equal(points({ correct: true, mult: 3, ansMs: 10000, elapsedMs: 0, streakBefore: 9 }), 630);
});
test('readMs: 3 s + 1 s per 15 words, max 6 s', () => {
  assert.equal(readMs('a b c'), 3000);
  assert.equal(readMs(Array(15).fill('w').join(' ')), 4000);
  assert.equal(readMs(Array(200).fill('w').join(' ')), 6000);
});
test('ranks: ties -> lower total time wins', () => {
  const l = assignRanks([
    { uid: 'a', score: 100, totalMs: 9000, correct: 1 },
    { uid: 'b', score: 100, totalMs: 5000, correct: 1 },
    { uid: 'c', score: 300, totalMs: 9999, correct: 2 },
  ]);
  assert.deepEqual(l.map((p) => p.uid), ['c', 'b', 'a']);
  assert.deepEqual(l.map((p) => p.rank), [1, 2, 3]);
});
test('wilaya battle: avg of top 20, min 5 players', () => {
  const ps = [];
  for (let i = 0; i < 25; i++) ps.push({ wilaya: 16, score: i < 20 ? 100 : 0 });
  for (let i = 0; i < 4; i++) ps.push({ wilaya: 19, score: 1000 });
  for (let i = 0; i < 5; i++) ps.push({ wilaya: 31, score: 50 });
  const w = wilayaBattle(ps);
  assert.deepEqual(w.map((x) => x.w), [16, 31]);
  assert.equal(w[0].avg, 100);
});
test('percentile and division points', () => {
  assert.equal(betterThanPct(1, 101), 100);
  assert.equal(betterThanPct(101, 101), 0);
  assert.equal(divisionGamePoints({ rank: 1, n: 1000, finished: true, goldenOk: true, prepDone: true }), 130);
  assert.equal(divisionGamePoints({ rank: 1000, n: 1000, finished: true, goldenOk: false, prepDone: false }), 20);
});
test('timeline: round cards, 4 steps per question, end', () => {
  const qs = [
    { round: 'warmup', kind: 'recall', text: 'x' }, { round: 'warmup', kind: 'recall', text: 'x' },
    { round: 'golden', kind: 'boss', text: 'x' },
  ];
  const tl = buildTimeline({ starts_at: 0, questions: qs });
  assert.deepEqual(tl.map((s) => s.type).join(','), 'round,q,reveal,ranks,q,reveal,ranks,round,q,reveal,ranks,end');
  const q0 = tl[1];
  assert.equal(q0.at, 3000); assert.equal(q0.t_open, 6000); assert.equal(q0.t_close, 16000);
  // 15-question real game lasts about 12-15 min
  const kinds = ['recall', 'recall', 'concept', 'concept', 'concept', 'concept', 'concept', 'document', 'calc', 'concept',
    'document', 'calc', 'document', 'boss', 'boss'];
  const rounds = ['warmup', 'warmup', 'warmup', 'warmup', 'warmup', 'bac', 'bac', 'bac', 'bac', 'bac', 'bac', 'final', 'final',
    'final', 'golden'];
  const t2 = buildTimeline({ starts_at: 0, questions: kinds.map((k, i) => ({ kind: k, round: rounds[i], text: 'w '.repeat(20) })) });
  const min = t2[t2.length - 1].at / 60000;
  assert.ok(min > 9 && min < 16, `game length ${min} min`);
});
