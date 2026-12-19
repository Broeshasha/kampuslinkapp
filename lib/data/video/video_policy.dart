/// Videos (phase D): the pure rules (no Flutter, no I/O) so they are easy to
/// test. Founder decisions 19 Dec:
/// - preload up to 3 next videos on Wi-Fi + phones with more than 3 GB RAM;
///   only the next 1 (lite 480p) on mobile data, data saver or low-RAM phones;
/// - at most 2 live players (the one on screen + the next one);
/// - the 2nd and 3rd next only get their first seconds (a small head file);
/// - played videos go into an LRU disk cache of 200 MB (100 MB when the phone
///   has less than 1 GB free);
/// - a break after 10 videos; after 23:00 a calm rest line, no streaks.
library;

/// What the phone's network and memory allow.
class VideoNetState {
  const VideoNetState({
    required this.online,
    required this.metered,
    required this.dataSaver,
    required this.lowRam,
  });

  /// Unknown = treat like mobile data (the careful side).
  static const unknown = VideoNetState(online: true, metered: true, dataSaver: false, lowRam: true);

  final bool online;

  /// Mobile data (or any network Android calls metered).
  final bool metered;
  final bool dataSaver;

  /// 3 GB of RAM or less, or Android's "low RAM device" (device_class.dart).
  final bool lowRam;

  /// The generous mode: Wi-Fi, no data saver, a phone with more than 3 GB.
  bool get full => online && !metered && !dataSaver && !lowRam;
}

class PreloadPlan {
  const PreloadPlan({required this.ahead, required this.lite, required this.headBytes});

  /// How many next videos get anything ahead of time (0, 1 or 3).
  final int ahead;

  /// Stream the 480p file.
  final bool lite;

  /// Bytes of the 2nd..ahead-th next video kept as a head file (first seconds).
  final int headBytes;
}

/// First seconds of a 720p video (~1.5 Mbit/s): about 4 s.
const videoHeadBytes = 768 * 1024;

PreloadPlan preloadPlan(VideoNetState s) {
  if (!s.online) return const PreloadPlan(ahead: 0, lite: true, headBytes: 0);
  if (s.full) return const PreloadPlan(ahead: 3, lite: false, headBytes: videoHeadBytes);
  return const PreloadPlan(ahead: 1, lite: true, headBytes: 0);
}

/// Most live player instances at once (on screen + the next one).
const maxLivePlayers = 2;

/// Which feed positions get what, with the student at [current] in a feed of
/// [length] videos. [live] = players to keep (at most [maxLivePlayers]),
/// [heads] = positions whose first seconds are fetched to disk.
({List<int> live, List<int> heads}) preloadSlots(int current, int length, PreloadPlan plan) {
  final live = <int>[if (current >= 0 && current < length) current];
  if (plan.ahead >= 1 && current + 1 < length) live.add(current + 1);
  final heads = <int>[
    for (var i = current + 2; i <= current + plan.ahead && i < length; i++) i,
  ];
  return (live: live.take(maxLivePlayers).toList(), heads: heads);
}

// ---------------------------------------------------------------- disk cache

const videoCacheBig = 200 * 1024 * 1024;
const videoCacheSmall = 100 * 1024 * 1024;
const _gb = 1024 * 1024 * 1024;

/// 200 MB, or 100 MB when the phone has less than 1 GB free. Unknown = 200 MB.
int videoCacheBudget(int? freeBytes) => freeBytes != null && freeBytes < _gb ? videoCacheSmall : videoCacheBig;

class CacheEntry {
  const CacheEntry(this.name, this.bytes, this.lastUsedMs);
  final String name;
  final int bytes;
  final int lastUsedMs;
}

/// Least recently used first, until the rest fits in [budget]. Entries in
/// [keep] (the video playing now) are never removed.
List<String> lruEvictions(List<CacheEntry> entries, int budget, {Set<String> keep = const {}}) {
  var total = entries.fold<int>(0, (s, e) => s + e.bytes);
  if (total <= budget) return const [];
  final order = [...entries]..sort((a, b) {
      final c = a.lastUsedMs.compareTo(b.lastUsedMs);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  final out = <String>[];
  for (final e in order) {
    if (total <= budget) break;
    if (keep.contains(e.name)) continue;
    out.add(e.name);
    total -= e.bytes;
  }
  return out;
}

// ---------------------------------------------------------------- healthy use

/// A pause offer after every 10 videos in one session.
const videoBreakEvery = 10;

bool offerBreakAfter(int watchedThisSession) => watchedThisSession > 0 && watchedThisSession % videoBreakEvery == 0;

/// 23:00-05:00: a calm rest line (no streaks, no push to continue).
bool isRestTime(DateTime now) => now.hour >= 23 || now.hour < 5;

/// A skip = left before 2 seconds.
const quickSkipMs = 2000;

/// Quartile marks reached at [positionMs] of [durationMs] (25, 50, 75).
List<int> quartilesReached(int positionMs, int durationMs) {
  if (durationMs <= 0) return const [];
  final f = positionMs / durationMs;
  return [for (final q in const [25, 50, 75]) if (f >= q / 100) q];
}
