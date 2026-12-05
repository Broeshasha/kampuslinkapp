import '../tokens.dart';

/// What a Reels item is. Reels works fully with ZERO videos: the base feed
/// is quizzes, flash cards, carousels and "did you know" cards; videos are an
/// extra kind mixed in when they exist.
enum ReelKind { quiz, flash, carousel, fact, video }

class ReelItem {
  const ReelItem({
    required this.id,
    required this.kind,
    required this.subject,
    required this.data,
    this.chapter = 0,
    this.cached = true,
    this.weakSpot = false,
  });

  final String id;
  final ReelKind kind;
  final FSubject subject;
  final int chapter;

  /// quiz: question, options, correct, solution
  /// flash: front, back
  /// carousel: title, slides[]
  /// fact: text
  /// video: title, seconds, size_mb, important, style ('predict'), pause_at,
  ///        pause_question, pause_options, pause_correct, captions[],
  ///        keywords[], script[], frames[], quiz (a quiz item map)
  final Map<String, dynamic> data;

  /// On the phone (downloaded / cached): usable offline.
  final bool cached;

  /// From the student's weak spots (some, not all).
  final bool weakSpot;

  bool get important => kind == ReelKind.video && data['important'] == true;
}

/// Local feed rule until the Worker orders the feed (DESIGN_SPEC 6.8):
/// - no videos -> the base items only (never an empty state);
/// - with videos: about 6 videos for every 4 other items (blocks of 3
///   videos + 2 others) while both last;
/// - every important video is followed by its own quiz;
/// - offline -> cached items only; if nothing is cached, [fallback].
List<ReelItem> buildReelFeed({
  required List<ReelItem> base,
  List<ReelItem> videos = const [],
  bool offline = false,
  List<ReelItem> fallback = const [],
}) {
  List<ReelItem> keep(List<ReelItem> l) => offline
      ? [
          for (final i in l)
            if (i.cached) i,
        ]
      : l;
  final b = keep(base);
  final v = keep(videos);
  final out = <ReelItem>[];
  void addVideo(ReelItem video) {
    out.add(video);
    final quiz = video.data['quiz'];
    if (video.important && quiz is Map) {
      out.add(
        ReelItem(
          id: '${video.id}-quiz',
          kind: ReelKind.quiz,
          subject: video.subject,
          chapter: video.chapter,
          cached: video.cached,
          data: {...quiz.cast<String, dynamic>(), 'after_video': true},
        ),
      );
    }
  }

  var bi = 0, vi = 0;
  while (bi < b.length || vi < v.length) {
    for (var k = 0; k < 3 && vi < v.length; k++) {
      addVideo(v[vi++]);
    }
    for (var k = 0; k < 2 && bi < b.length; k++) {
      out.add(b[bi++]);
    }
    if (vi >= v.length) {
      while (bi < b.length) {
        out.add(b[bi++]);
      }
    }
  }
  if (out.isEmpty) return fallback; // starter-pack items: always on the phone
  return out;
}

enum Net { wifi, mobile, offline }

/// What the player does with one video (PHASE2_PLAN playback rules).
class PlayDecision {
  const PlayDecision({
    required this.autoplay,
    required this.showCover,
    required this.fullCaptions,
  });

  final bool autoplay;

  /// Cover + play button + size (mobile data, first video of the session).
  final bool showCover;

  /// Phone on silent -> full captions; with sound -> keyword captions.
  final bool fullCaptions;
}

/// Wi-Fi: autoplay. Mobile data: cover + play + size until the student taps
/// once, then autoplay for the session. Cached: always autoplay. Offline and
/// not cached: not shown at all (the feed filters it out).
PlayDecision decidePlay({
  required Net net,
  required bool cached,
  required bool sessionUnlocked,
  required bool silent,
  String autoplaySetting = 'wifi', // wifi (default) / always / never
}) {
  final auto = switch (autoplaySetting) {
    'never' => false,
    'always' => cached || net != Net.offline,
    _ => cached || net == Net.wifi || (net == Net.mobile && sessionUnlocked),
  };
  return PlayDecision(autoplay: auto, showCover: !auto, fullCaptions: silent);
}

/// A stall longer than this offers "read it instead".
const stallLimit = Duration(seconds: 4);
