// Night Battle additions: figures (+5 s, hello list), 3-option questions, live board (neighbours, real counts,
// speed bonus).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  answerMs, buildTimeline, figuresOf, neighbours, points, pointsParts, questionOk, revealDist, showCount,
  SHOW_COUNT_MIN,
} from '../src/scoring.js';
import { replayPayload } from '../src/replay.js';

const fig = { asset: { svg: '<svg viewBox="0 0 10 10"><rect fill="{{bg}}"/></svg>', height: 220, alt: { ar: 'شكل', en: 'figure' } } };

test('a figure adds 5 s to the answer time, in the timeline too', () => {
  assert.equal(answerMs('recall'), 10000);
  assert.equal(answerMs('recall', fig), 15000);
  assert.equal(answerMs('unknown', fig), 20000);
  const tl = buildTimeline({ starts_at: 0, questions: [
    { round: 'warmup', kind: 'recall', text: 'a' },
    { round: 'warmup', kind: 'recall', text: 'b', fig },
  ] });
  const qs = tl.filter((s) => s.type === 'q');
  assert.deepEqual(qs.map((s) => s.ans_ms), [10000, 15000]);
  assert.equal(qs[1].t_close - qs[1].t_open, 15000);
});

test('hello carries the figures (index + figure object) so late joiners have them', () => {
  const g = { questions: [{ text: 'a' }, { text: 'b', fig }, { text: 'c' }] };
  assert.deepEqual(figuresOf(g), [{ i: 1, fig }]);
  assert.deepEqual(figuresOf({ questions: [] }), []);
});

test('replay passes the figure and its longer timer', () => {
  const r = replayPayload({ id: 'g', starts_at: 0, questions: [{ round: 'core', kind: 'concept', text: 't',
    opts: ['a', 'b', 'c'], correct: 2, fig }] }, {}, 1000);
  assert.deepEqual(r.body.questions[0].fig, fig);
  assert.equal(r.body.questions[0].ans_ms, 20000);
  assert.equal(r.body.questions[0].opts.length, 3);
});

test('3 or 4 options; correct inside them; figure must be an object', () => {
  const base = { text: 't', round: 'warmup', opts: ['a', 'b', 'c'], correct: 2 };
  assert.equal(questionOk(base), true);
  assert.equal(questionOk({ ...base, opts: ['a', 'b', 'c', 'd'], correct: 3 }), true);
  assert.equal(questionOk({ ...base, correct: 3 }), false);
  assert.equal(questionOk({ ...base, opts: ['a', 'b'] }), false);
  assert.equal(questionOk({ ...base, opts: ['a', 'b', 'c', 'd', 'e'] }), false);
  assert.equal(questionOk({ ...base, fig }), true);
  assert.equal(questionOk({ ...base, fig: 'v1/x.svg' }), false);
  assert.equal(questionOk({ ...base, round: undefined }), false);
});

test('reveal % has one entry per option (3-option question)', () => {
  assert.deepEqual(revealDist([2, 1, 1, 0], 3, 4), [50, 25, 25]);
  assert.deepEqual(revealDist([0, 0, 0, 0], 4, 0), [0, 0, 0, 0]);
});

test('player count: the real number only from 50 up', () => {
  assert.equal(SHOW_COUNT_MIN, 50);
  assert.equal(showCount(49), null);
  assert.equal(showCount(50), 50);
  assert.equal(showCount(340), 340);
});

test('neighbours: who is just above / below and the gap', () => {
  const list = [{ name: 'a', score: 300 }, { name: 'b', score: 280 }, { name: 'c', score: 200 }];
  assert.deepEqual(neighbours(list, 0), [null, null, 'b', 20]);
  assert.deepEqual(neighbours(list, 1), ['a', 20, 'c', 80]);
  assert.deepEqual(neighbours(list, 2), ['b', 80, null, null]);
  assert.deepEqual(neighbours([{ name: 'x', score: 0 }], 0), [null, null, null, null]);
});

test('speed bonus is the part of the points shown to the player', () => {
  const fast = pointsParts({ correct: true, mult: 1, ansMs: 10000, elapsedMs: 0, streakBefore: 0 });
  assert.deepEqual(fast, { total: 150, speed: 50, streak: 0 });
  const streak = pointsParts({ correct: true, mult: 2, ansMs: 10000, elapsedMs: 5000, streakBefore: 2 });
  assert.deepEqual(streak, { total: 290, speed: 50, streak: 40 });
  assert.equal(points({ correct: true, mult: 2, ansMs: 10000, elapsedMs: 5000, streakBefore: 2 }), 290);
  assert.deepEqual(pointsParts({ correct: false, mult: 3, ansMs: 1, elapsedMs: 0, streakBefore: 0 }),
    { total: 0, speed: 0, streak: 0 });
});
