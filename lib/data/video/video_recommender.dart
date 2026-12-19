import 'video_history.dart';
import 'video_models.dart';

/// Reels order (phase D, founder 19 Dec). Pure: same inputs, same order.
///
/// Brain on:  recent misconceptions -> weak skills -> today's plan skills ->
///            current / next-ready chapter -> bac frequency -> unseen first.
/// Brain off: chapter order + bac frequency + unseen.
/// Rules: never 3 of one subject in a row; rotate styles; about 1 in 8 is a
/// "discover" from another subject of the stream; a skip under 2 s lowers that
/// item; a mistake video comes back only after 7 days and only if the mistake
/// happened again after it was shown.
class RecoContext {
  const RecoContext({
    required this.brainOn,
    required this.today,
    this.misconceptionDays = const {},
    this.weakSkills = const {},
    this.planSkills = const {},
    this.currentChapter = const {},
  });

  final bool brainOn;

  /// Brain day (box_migration.dart brainDayOf).
  final int today;

  /// misconception id -> the brain days the student made it (brain plan state).
  final Map<String, List<int>> misconceptionDays;
  final Set<String> weakSkills;
  final Set<String> planSkills;

  /// module id -> the chapter number the student is in now.
  final Map<int, int> currentChapter;
}

/// Days a misconception counts as "recent" and the wait before a mistake video comes back.
const mistakeRecentDays = 7;
const mistakeReshowDays = 7;

/// Every [discoverEvery]-th video comes from another subject.
const discoverEvery = 8;

/// May this mistake video be shown now?
bool mistakeEligible(VideoItem v, VideoSeen seen, RecoContext ctx) {
  final mc = v.misconception;
  if (mc == null) return false;
  final days = ctx.misconceptionDays[mc] ?? const <int>[];
  final shown = seen.mistakeShownDay;
  if (shown == null) return days.any((d) => d >= ctx.today - mistakeRecentDays);
  if (ctx.today - shown < mistakeReshowDays) return false;
  return days.any((d) => d > shown); // the mistake came back after the video
}

/// The item's tier (bigger = earlier). null = not for Reels now.
double? _tier(VideoItem v, VideoSeen seen, RecoContext ctx) {
  if (v.kind == VideoKind.mistake) {
    if (!ctx.brainOn) return null;
    return mistakeEligible(v, seen, ctx) ? 6 : null;
  }
  if (ctx.brainOn && v.skill != null) {
    if (ctx.weakSkills.contains(v.skill)) return 5;
    if (ctx.planSkills.contains(v.skill)) return 4;
  }
  final cur = ctx.currentChapter[v.moduleId];
  final ch = v.chapter;
  if (ch == null || cur == null) return 2; // chapter order decides inside the tier
  if (ch == cur) return 3;
  if (ch == cur + 1) return 2.5; // next ready chapter
  if (ch < cur) return 2;
  return 1; // later chapters
}

/// A small, stable tie-break (same day, same order).
int _tie(String id, int day) {
  var h = 0x811c9dc5 ^ day;
  for (final c in id.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

/// Score: tier first; then chapter order (earlier chapters first); then bac
/// frequency; then unseen first. A finished video goes behind every unfinished
/// one; each skip under 2 s costs more than 2 chapters of order.
double videoScore(VideoItem v, VideoSeen seen, RecoContext ctx) {
  final t = _tier(v, seen, ctx);
  if (t == null) return double.negativeInfinity;
  var s = t * 1e6;
  final ch = v.chapter;
  if (ch != null) s += (100 - ch.clamp(0, 99)) * 1000;
  s += v.bac * 100;
  if (!seen.seen) {
    s += 200; // unseen first
  } else if (seen.completes > 0) {
    s -= 1e7; // finished: to the back of the feed
  } else {
    s -= 400; // started, not finished
  }
  s -= 2500 * seen.quickSkips.clamp(0, 4); // skipped under 2 s
  return s;
}

/// The Reels list: [count] videos (or fewer) from [pool].
List<VideoItem> recommendVideos({
  required List<VideoItem> pool,
  required VideoHistory history,
  required RecoContext ctx,
  int count = 30,
}) {
  final scored = <({VideoItem v, double s, int tie})>[
    for (final v in pool)
      if (videoScore(v, history.of(v.id), ctx) case final s when s.isFinite) (v: v, s: s, tie: _tie(v.id, ctx.today)),
  ]..sort((a, b) {
      final c = b.s.compareTo(a.s);
      return c != 0 ? c : a.tie.compareTo(b.tie);
    });
  final out = <VideoItem>[];
  final left = [...scored];
  while (out.length < count && left.isNotEmpty) {
    final slot = out.length;
    final prev = out.isEmpty ? null : out.last;
    final twoSame = out.length >= 2 && out[out.length - 1].moduleId == out[out.length - 2].moduleId;
    final blocked = twoSame ? out.last.moduleId : null;
    final discover = slot % discoverEvery == discoverEvery - 1;
    final recent = {for (final v in out.skip(out.length > 7 ? out.length - 7 : 0)) v.moduleId};

    double adj(({VideoItem v, double s, int tie}) e) =>
        e.s - (prev != null && e.v.style.isNotEmpty && e.v.style == prev.style ? 150 : 0);

    ({VideoItem v, double s, int tie})? best;
    // discover: 2 = a subject not in the last 7, 1 = not the previous one, 0 = any
    bool ok(({VideoItem v, double s, int tie}) e, int level) {
      if (blocked != null && e.v.moduleId == blocked) return false;
      if (level >= 2 && recent.contains(e.v.moduleId)) return false;
      if (level >= 1 && prev != null && e.v.moduleId == prev.moduleId) return false;
      return true;
    }

    for (final level in discover ? const [2, 1, 0] : const [0]) {
      for (final e in left) {
        if (!ok(e, level)) continue;
        if (best == null || adj(e) > adj(best) || (adj(e) == adj(best) && e.tie < best.tie)) best = e;
      }
      if (best != null) break;
    }
    // only one subject left: the 3-in-a-row rule gives way (never an empty feed)
    best ??= left.first;
    out.add(best.v);
    left.remove(best);
  }
  return out;
}
