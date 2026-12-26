/// One item of the Reels feed (Phase 2). Today: flash cards and questions
/// from the student's own lessons. [VideoReel] is the slot for the video
/// player: the type exists so the feed, the pager and the tests already
/// know about it, but no source produces one yet and the page does not
/// show it ([reelsVideosEnabled] = false).
sealed class Reel {
  const Reel({
    required this.id,
    required this.moduleId,
    this.lessonId,
    this.language = 'ar',
  });

  /// Stable id: `c:<card id>`, `q:<question id>`, `v:<video id>`.
  final String id;
  final int moduleId;
  final int? lessonId;

  /// Language of the content itself (may differ from the app language).
  final String language;
}

/// A flash card: front, tap to flip, back + «Again» / «I knew it».
final class FlashReel extends Reel {
  const FlashReel({
    required this.cardId,
    required super.moduleId,
    required this.front,
    required this.back,
    super.lessonId,
    super.language,
  }) : super(id: 'c:$cardId');

  final int cardId;
  final String front, back;
}

/// A multiple-choice question from a lesson. [correct] is the index in
/// [options] as stored in the lesson file (options are never reordered
/// here, only on screen, so the saved choice is the source's own index).
final class QuestionReel extends Reel {
  const QuestionReel({
    required this.questionId,
    required super.moduleId,
    required this.prompt,
    required this.options,
    required this.correct,
    this.explanation = '',
    super.lessonId,
    super.language,
  }) : super(id: 'q:$questionId');

  final int questionId;
  final String prompt;
  final List<String> options;
  final int correct;
  final String explanation;
}

/// A short lesson video (later). Fields the player will need; the player
/// widget slots into the pager's switch on this type.
final class VideoReel extends Reel {
  const VideoReel({
    required this.videoId,
    required super.moduleId,
    required this.title,
    required this.manifestUrl,
    this.coverUrl,
    this.seconds = 0,
    this.sizeMb = 0,
    this.quiz,
    super.lessonId,
    super.language,
  }) : super(id: 'v:$videoId');

  final String videoId;
  final String title;

  /// HLS manifest on the CDN (versioned path).
  final String manifestUrl;
  final String? coverUrl;
  final int seconds;
  final double sizeMb;

  /// The question shown right after an important video.
  final QuestionReel? quiz;
}

/// Off until the video player exists: the page drops [VideoReel] items.
const reelsVideosEnabled = false;

/// Where the feed comes from. Today: the phone ([LocalReelFeedSource]).
/// Later a server-ordered feed (a Cloudflare Worker) implements the same
/// interface and replaces it through `reelFeedSourceProvider`
/// (reels_source.dart).
abstract interface class ReelFeedSource {
  /// The feed for today in [lang] (the app language). Nothing available =
  /// an empty list.
  Future<List<Reel>> load(String lang);
}
