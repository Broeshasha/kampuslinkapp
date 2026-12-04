// Pure schedule rules (no I/O, unit-tested in test/next.test.mjs).

// stream (Night Battle, se / m / mtm): only that stream's games (a shared-night game lists every stream).
// No stream: every game (the old weekly Live schedule had no streams).
export function upcoming(games, now, stream) {
  return (games || []).filter((g) => g.starts_at + 25 * 60000 > now)
    .filter((g) => !stream || !Array.isArray(g.streams) || g.streams.includes(stream))
    .sort((a, b) => a.starts_at - b.starts_at);
}
