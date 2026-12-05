// Night Battle replay (next day, alone, no ranking) and solutions for /report. Pure: unit-tested in
// test/replay.test.mjs. The replay gives the questions WITH answers, so it is served only after the game has
// ended (its results file exists) and only until replay_until (starts_at + replay hours, 24 h by default).
import { answerMs, readMs } from './scoring.js';

export const REPLAY_HOURS = 24;

export function replayUntil(game, hours = REPLAY_HOURS) {
  return Number(game.replay_until) || (Number(game.starts_at) || 0) + hours * 3600000;
}

// -> { status, body }. results = the game's results file (null = the game has not ended yet).
export function replayPayload(game, results, now, hours = REPLAY_HOURS) {
  if (!game || !Array.isArray(game.questions)) return { status: 404, body: { error: 'not_found' } };
  if (!results) return { status: 409, body: { error: 'not_ended' } };
  const until = replayUntil(game, hours);
  if (now >= until) return { status: 410, body: { error: 'replay_over', replay_until: until } };
  return {
    status: 200,
    body: {
      game_id: game.id, subject: game.subject || null, starts_at: game.starts_at, replay_until: until,
      bac_night: !!game.bac_night,
      questions: game.questions.map((q, i) => ({
        i, round: q.round, kind: q.kind || 'concept', text: q.text, opts: q.opts, correct: q.correct,
        sol: q.sol || '', bac: Number.isInteger(q.bac_year) ? q.bac_year : null,
        fig: q.fig || null, read_ms: readMs(q.text), ans_ms: answerMs(q.kind, q.fig),
      })),
    },
  };
}

// Results files written before solutions were stored: add each question's solution from the game file.
export function withSolutions(questions, game) {
  const byId = new Map(((game && game.questions) || []).map((q) => [q.id, q.sol || '']));
  return (questions || []).map((q) => (q && q.sol === undefined ? { ...q, sol: byId.get(q.id) || '' } : q));
}
