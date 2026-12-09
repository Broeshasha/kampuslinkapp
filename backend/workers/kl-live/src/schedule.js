// Pure schedule rules (no I/O, unit-tested in test/next.test.mjs).

// stream (Night Battle, se / m / mtm): only that stream's games (a shared-night game lists every stream).
// No stream: every game (the old weekly Live schedule had no streams).
export function upcoming(games, now, stream) {
  return (games || []).filter((g) => g.starts_at + 25 * 60000 > now)
    .filter((g) => !stream || !Array.isArray(g.streams) || g.streams.includes(stream))
    .sort((a, b) => a.starts_at - b.starts_at);
}

// /live/admin/status/<id> answer. starts_at (Ramadan, Dec 2026): tools/nb/arm_nb.py arms a game again when the
// schedule moved its start (Ramadan dates changed after the moon sighting) and the game has not started.
export function armStatus(game, step, tl, players, connected, ended) {
  return { id: game?.id, starts_at: game?.starts_at, step, steps: tl?.length, players, connected, ended: !!ended };
}
