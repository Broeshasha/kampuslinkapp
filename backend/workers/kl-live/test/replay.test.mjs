// Night Battle replay: served only after the game ended and until replay_until; solutions for old results.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { replayPayload, replayUntil, withSolutions } from '../src/replay.js';

const start = Date.UTC(2026, 11, 13, 19, 30);
const game = {
  id: 'nb-2026-12-13-se', subject: 'maths', starts_at: start, bac_night: false,
  questions: [
    { id: 'nb-2026-12-13-se-1', round: 'warmup', kind: 'recall', text: 'q1', opts: ['a', 'b', 'c', 'd'], correct: 2, sol: 's1' },
    { id: 'nb-2026-12-13-se-2', round: 'bac', kind: 'calc', text: 'q2', opts: ['a', 'b', 'c', 'd'], correct: 0, sol: 's2', bac_year: 2019 },
    { id: 'nb-2026-12-13-se-3', round: 'core', kind: 'concept', text: 'q3', opts: ['a', 'b', 'c', 'd'], correct: 1 },
  ],
};
const results = { game_id: game.id, questions: [] };

test('not served before the game ended (no results file)', () => {
  const r = replayPayload(game, null, start + 3600000);
  assert.equal(r.status, 409);
  assert.equal(r.body.error, 'not_ended');
  assert.equal(JSON.stringify(r.body).includes('correct'), false);
});

test('served after the end, with answers, solutions, timers and bac years', () => {
  const r = replayPayload(game, results, start + 3600000);
  assert.equal(r.status, 200);
  assert.equal(r.body.replay_until, start + 24 * 3600000);
  assert.equal(r.body.questions.length, 3);
  assert.deepEqual(r.body.questions.map((q) => q.correct), [2, 0, 1]);
  assert.deepEqual(r.body.questions.map((q) => q.bac), [null, 2019, null]);
  assert.equal(r.body.questions[2].sol, '');
  assert.equal(r.body.questions[0].ans_ms, 10000);
  assert.equal(r.body.questions[1].ans_ms, 30000);
  assert.equal(r.body.questions[0].read_ms, 3000);
});

test('gone after replay_until; unknown game = 404', () => {
  assert.equal(replayPayload(game, results, start + 24 * 3600000).status, 410);
  assert.equal(replayPayload(game, results, start + 2 * 3600000, 1).status, 410);
  assert.equal(replayPayload(null, results, start).status, 404);
  assert.equal(replayUntil({ starts_at: 5, replay_until: 99 }), 99);
});

test('old results get the solutions from the game file', () => {
  const out = withSolutions([{ id: 'nb-2026-12-13-se-2', text: 'q2' }, { id: 'x', sol: 'kept' }], game);
  assert.deepEqual(out.map((q) => q.sol), ['s2', 'kept']);
  assert.deepEqual(withSolutions([{ id: 'y' }], null).map((q) => q.sol), ['']);
});
