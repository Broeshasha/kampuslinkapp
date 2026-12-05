// Pure game rules for KampusLink Live (LIVE_DESIGN.md 3a-3c, 7). No I/O here: unit-tested in test/scoring.test.mjs.

export const KIND_MS = { recall: 10000, concept: 15000, document: 25000, calc: 30000, boss: 60000 };
export const ROUND_MULT = { warmup: 1, bac: 1, final: 2, golden: 3 };
export const GRACE_MS = 1000;        // accepted after the timer ends (+ half RTT, capped)
export const HALF_RTT_CAP_MS = 300;   // 1000 + 300 + shard flush 150 < suspense 1800 (350 ms margin)
export const SUSPENSE_MS = 1800;     // timer end -> reveal (covers grace + shard batch flush)
export const REVEAL_MS = 4000;
export const RANKS_MS = 3000;
export const ROUND_CARD_MS = 3000;
export const FIG_EXTRA_MS = 5000;     // a question with a figure gets 5 s more to answer
export const SHOW_COUNT_MIN = 50;     // a real player count is shown only when >= 50 (LIVE_DESIGN 4.2)

export function readMs(text) {
  const words = String(text || '').trim().split(/\s+/).filter(Boolean).length;
  return Math.min(6000, 3000 + 1000 * Math.floor(words / 15));
}

// Answer time of a question: by kind, + FIG_EXTRA_MS when it has a figure. The ONE place for the timer.
export function answerMs(kind, fig = null) {
  return (KIND_MS[kind] || KIND_MS.concept) + (fig ? FIG_EXTRA_MS : 0);
}

// streakBefore = correct answers in a row before this question. -> { total, speed, streak } (speed and streak
// = the bonus points inside total, shown to the player).
export function pointsParts({ correct, mult, ansMs, elapsedMs, streakBefore }) {
  if (!correct) return { total: 0, speed: 0, streak: 0 };
  const m = mult || 1;
  const left = Math.max(0, Math.min(1, 1 - elapsedMs / ansMs));
  const streakNow = streakBefore + 1;
  const streakBonus = streakNow >= 3 ? Math.min(0.6, 0.2 * (streakNow - 2)) : 0;
  const total = Math.round(100 * m * (1 + 0.5 * left + streakBonus));
  const speed = Math.round(100 * m * 0.5 * left);
  return { total, speed, streak: Math.round(100 * m * streakBonus) };
}

export function points(args) {
  return pointsParts(args).total;
}

// The real player count, or null below SHOW_COUNT_MIN (never a made-up number).
export function showCount(n) {
  return n >= SHOW_COUNT_MIN ? n : null;
}

// % of players per option, as many entries as the question has options (3 or 4).
export function revealDist(counts, nOpts, total) {
  return counts.slice(0, nOpts).map((d) => Math.round((d / Math.max(1, total)) * 100));
}

// Live board line of the player at index i of the ranked list: who is just above and just below (username and
// score only) -> [aboveName, pointsToPassThem, belowName, pointsAhead] (null when none).
export function neighbours(list, i) {
  const p = list[i];
  const a = i > 0 ? list[i - 1] : null;
  const b = i + 1 < list.length ? list[i + 1] : null;
  return [a ? a.name : null, a ? Math.max(0, a.score - p.score) : null,
    b ? b.name : null, b ? Math.max(0, p.score - b.score) : null];
}

// Figures of a game for the hello message: [{ i, fig }] (inline figure objects, sent before the start so a phone
// has them ready; no answer in them).
export function figuresOf(game) {
  return (game.questions || []).map((q, i) => (q.fig ? { i, fig: q.fig } : null)).filter(Boolean);
}

// A question the admin may store: text, 3 or 4 options, correct inside them, a round, optional figure object.
export function questionOk(q) {
  return !!(q && q.text && Array.isArray(q.opts) && (q.opts.length === 3 || q.opts.length === 4)
    && Number.isInteger(q.correct) && q.correct >= 0 && q.correct < q.opts.length && q.round
    && (q.fig === undefined || q.fig === null || (typeof q.fig === 'object' && !Array.isArray(q.fig))));
}

// Ties: same score -> lower total answer time wins; then more correct; then uid (stable).
export function compareRank(a, b) {
  return (b.score - a.score) || (a.totalMs - b.totalMs) || (b.correct - a.correct) || (a.uid < b.uid ? -1 : a.uid > b.uid ? 1 : 0);
}

export function assignRanks(players) {
  const list = [...players].sort(compareRank);
  list.forEach((p, idx) => { p.rank = idx + 1; });
  return list;
}

// Wilaya score of a game = average score of its top `top` players, min `min` players to be ranked.
export function wilayaBattle(players, top = 20, min = 5) {
  const by = new Map();
  for (const p of players) {
    if (!p.wilaya) continue;
    if (!by.has(p.wilaya)) by.set(p.wilaya, []);
    by.get(p.wilaya).push(p.score);
  }
  const rows = [];
  for (const [w, scores] of by) {
    if (scores.length < min) continue;
    scores.sort((a, b) => b - a);
    const best = scores.slice(0, top);
    rows.push({ w, avg: Math.round(best.reduce((s, x) => s + x, 0) / best.length), n: scores.length });
  }
  rows.sort((a, b) => b.avg - a.avg || b.n - a.n || a.w - b.w);
  return rows;
}

// "Better than 72%" (share of other players strictly below me).
export function betterThanPct(rank, n) {
  if (n <= 1) return 100;
  return Math.round(((n - rank) / (n - 1)) * 100);
}

// Division points for one game (LIVE_DESIGN 13.2): by finishing percentile, top 1% = 100 ... last = 10.
export function divisionGamePoints({ rank, n, finished, goldenOk, prepDone }) {
  const pctFromTop = n <= 1 ? 0 : (rank - 1) / (n - 1); // 0 = first, 1 = last
  const base = pctFromTop <= 0.01 ? 100 : Math.round(100 - 90 * pctFromTop);
  return base + (finished ? 10 : 0) + (prepDone ? 10 : 0) + (goldenOk ? 10 : 0);
}

// Builds the absolute timeline of a game from its questions. fast = test speed factor (1 = real).
export function buildTimeline(game) {
  const f = game.speed || 1;
  const s = (ms) => Math.round(ms / f);
  const steps = [];
  let t = game.starts_at;
  let lastRound = null;
  game.questions.forEach((q, i) => {
    if (q.round !== lastRound) {
      steps.push({ type: 'round', round: q.round, at: t });
      t += s(ROUND_CARD_MS);
      lastRound = q.round;
    }
    const read = s(readMs(q.text));
    const ans = s(answerMs(q.kind, q.fig));
    const tOpen = t + read;
    const tClose = tOpen + ans;
    steps.push({ type: 'q', i, at: t, t_open: tOpen, t_close: tClose, read_ms: read, ans_ms: ans });
    // suspense is never sped up: it is the window that lets late answers (grace) reach the host
    steps.push({ type: 'reveal', i, at: tClose + SUSPENSE_MS });
    steps.push({ type: 'ranks', i, at: tClose + SUSPENSE_MS + s(REVEAL_MS) });
    t = tClose + SUSPENSE_MS + s(REVEAL_MS) + s(RANKS_MS);
  });
  steps.push({ type: 'end', at: t });
  return steps;
}
