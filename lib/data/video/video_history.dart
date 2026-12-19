import 'dart:convert';

/// What this phone remembers about each video (for the recommender and the
/// founder page). Kept on the phone only (prefs), no names, no server copy.
class VideoSeen {
  const VideoSeen({
    this.starts = 0,
    this.completes = 0,
    this.quickSkips = 0,
    this.lastMs = 0,
    this.mistakeShownDay,
  });

  final int starts;
  final int completes;

  /// Left in under 2 seconds.
  final int quickSkips;
  final int lastMs;

  /// Mistake videos: the brain day it was last shown.
  final int? mistakeShownDay;

  bool get seen => starts > 0;

  VideoSeen copyWith({int? starts, int? completes, int? quickSkips, int? lastMs, int? mistakeShownDay}) => VideoSeen(
    starts: starts ?? this.starts,
    completes: completes ?? this.completes,
    quickSkips: quickSkips ?? this.quickSkips,
    lastMs: lastMs ?? this.lastMs,
    mistakeShownDay: mistakeShownDay ?? this.mistakeShownDay,
  );

  Map<String, Object?> toJson() => {
    's': starts,
    'c': completes,
    'k': quickSkips,
    't': lastMs,
    'm': ?mistakeShownDay,
  };

  factory VideoSeen.fromJson(Object? v) {
    if (v is! Map) return const VideoSeen();
    int n(Object? x) => x is num ? x.toInt() : 0;
    return VideoSeen(
      starts: n(v['s']),
      completes: n(v['c']),
      quickSkips: n(v['k']),
      lastMs: n(v['t']),
      mistakeShownDay: v['m'] is num ? (v['m'] as num).toInt() : null,
    );
  }
}

/// Counts for the founder page (this phone).
class VideoCounts {
  const VideoCounts({
    this.starts = 0,
    this.completes = 0,
    this.skips = 0,
    this.unmutes = 0,
    this.practiceRuns = 0,
    this.practiceAnswers = 0,
    this.practiceRight = 0,
    this.q25 = 0,
    this.q50 = 0,
    this.q75 = 0,
  });

  final int starts, completes, skips, unmutes, practiceRuns, practiceAnswers, practiceRight, q25, q50, q75;

  Map<String, int> toJson() => {
    'starts': starts,
    'completes': completes,
    'skips': skips,
    'unmutes': unmutes,
    'practice_runs': practiceRuns,
    'practice_answers': practiceAnswers,
    'practice_right': practiceRight,
    'q25': q25,
    'q50': q50,
    'q75': q75,
  };

  factory VideoCounts.fromJson(Object? v) {
    if (v is! Map) return const VideoCounts();
    int n(String k) => v[k] is num ? (v[k] as num).toInt() : 0;
    return VideoCounts(
      starts: n('starts'),
      completes: n('completes'),
      skips: n('skips'),
      unmutes: n('unmutes'),
      practiceRuns: n('practice_runs'),
      practiceAnswers: n('practice_answers'),
      practiceRight: n('practice_right'),
      q25: n('q25'),
      q50: n('q50'),
      q75: n('q75'),
    );
  }

  VideoCounts add(String field, [int by = 1]) {
    final j = toJson();
    j[field] = (j[field] ?? 0) + by;
    return VideoCounts.fromJson(j);
  }
}

/// The whole history (one prefs value). At most [maxEntries] videos kept
/// (oldest dropped).
class VideoHistory {
  const VideoHistory(this.items, [this.counts = const VideoCounts()]);
  static const empty = VideoHistory({});
  static const maxEntries = 600;

  final Map<String, VideoSeen> items;
  final VideoCounts counts;

  VideoSeen of(String id) => items[id] ?? const VideoSeen();

  VideoHistory put(String id, VideoSeen s) {
    final next = {...items, id: s};
    if (next.length > maxEntries) {
      final order = next.entries.toList()..sort((a, b) => a.value.lastMs.compareTo(b.value.lastMs));
      for (final e in order.take(next.length - maxEntries)) {
        next.remove(e.key);
      }
    }
    return VideoHistory(next, counts);
  }

  VideoHistory count(String field, [int by = 1]) => VideoHistory(items, counts.add(field, by));

  String encode() => jsonEncode({
    'v': 1,
    'items': {for (final e in items.entries) e.key: e.value.toJson()},
    'counts': counts.toJson(),
  });

  static VideoHistory decode(String? raw) {
    if (raw == null || raw.isEmpty) return empty;
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return empty;
      final items = j['items'];
      return VideoHistory(
        {if (items is Map) for (final e in items.entries) '${e.key}': VideoSeen.fromJson(e.value)},
        VideoCounts.fromJson(j['counts']),
      );
    } on FormatException {
      return empty;
    }
  }
}
