// /live/next with ?stream= (Night Battle: one game per stream each night, or one shared game).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { armStatus, upcoming } from '../src/schedule.js';

const now = Date.UTC(2026, 11, 13, 18, 0);
const at = (h, m) => Date.UTC(2026, 11, 13, h, m);
const games = [
  { id: 'nb-2026-12-13-se', starts_at: at(19, 30), streams: ['se'] },
  { id: 'nb-2026-12-13-m', starts_at: at(19, 30), streams: ['m'] },
  { id: 'nb-2026-12-15-all', starts_at: at(19, 30) + 2 * 86400000, streams: ['se', 'm', 'mtm'] },
  { id: 'old-weekly', starts_at: at(19, 0), streams: undefined },
  { id: 'nb-2026-12-12-se', starts_at: at(19, 30) - 86400000, streams: ['se'] },
];

test('a stream sees only its own games and the shared ones', () => {
  assert.deepEqual(upcoming(games, now, 'se').map((g) => g.id), ['old-weekly', 'nb-2026-12-13-se', 'nb-2026-12-15-all']);
  assert.deepEqual(upcoming(games, now, 'mtm').map((g) => g.id), ['old-weekly', 'nb-2026-12-15-all']);
});

test('no stream: every upcoming game; a game 25 min after its start is gone', () => {
  assert.equal(upcoming(games, now, null).length, 4);
  assert.equal(upcoming(games, at(19, 56), 'se')[0].id, 'nb-2026-12-15-all');
});

test('admin status carries starts_at (arm_nb re-arms a game whose Ramadan start moved)', () => {
  const s = armStatus({ id: 'nb-2027-02-08-se', starts_at: at(20, 45) }, 0, [1, 2, 3], 0, 0, null);
  assert.deepEqual(s, { id: 'nb-2027-02-08-se', starts_at: at(20, 45), step: 0, steps: 3, players: 0, connected: 0,
    ended: false });
  assert.equal(armStatus(null, 0, null, 0, 0, null).starts_at, undefined);
});
