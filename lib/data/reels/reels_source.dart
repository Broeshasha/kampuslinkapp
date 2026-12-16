import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show isSignedInProvider;
import '../db/app_database.dart';
import '../learning/feed_repository.dart' show FeedCard;
import '../learning/learning_providers.dart' show feedProvider;
import '../lessons/lesson_content.dart' show pickLanguage;
import '../profile/study_level.dart' show visibleModulesProvider;
import '../providers.dart';
import 'reel.dart';

export 'reel.dart';

/// Reels without videos (founder, build 15 + 5 Dec): a vertical feed of
/// REAL content already on the phone - today's flash cards (due + new, the
/// student's own modules) mixed with questions of the lessons the student
/// opened. Nothing opened yet: questions of the student's subjects already
/// on the phone. Works offline (the phone's own copy). No counts, nothing
/// invented. Empty list = the page shows a calm card that leads to Study.
/// Nav V2 (founder 16 Dec): no hard stop at 30 any more; a gentle pause
/// every 30 cards (features/reels/reels_checkpoint.dart). Still a finite,
/// honest list: at most 120 (4 pauses), then the end card. Never endless.
const reelsMaxItems = 120;
const reelsMaxQuestions = 40;

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

Map<String, dynamic> _decode(String json) {
  try {
    return _map(jsonDecode(json));
  } on FormatException {
    return const {};
  }
}

/// A flash card reel, or null (figure / empty text: not readable here).
FlashReel? reelFromCard(FeedCard c, String lang) {
  final i18n = _decode(c.card.i18nJson);
  final code = pickLanguage(i18n.keys, lang);
  final t = _map(i18n[code]);
  if (t['figure'] != null) return null;
  final front = '${t['front'] ?? ''}'.trim();
  final back = '${t['back'] ?? ''}'.trim();
  if (front.isEmpty || back.isEmpty) return null;
  return FlashReel(
    cardId: c.card.id,
    moduleId: c.module.id,
    lessonId: c.card.lessonId,
    front: front,
    back: back,
    language: code,
  );
}

/// A question reel from a lesson question, or null when it cannot be
/// played as text (figure, option figures, bad options).
QuestionReel? reelFromQuestion(QuestionRow q, String lang) {
  final i18n = _decode(q.i18nJson);
  final code = pickLanguage(i18n.keys, lang);
  final t = _map(i18n[code]);
  if (t['figure'] != null || t['option_figures'] != null) return null;
  final prompt = '${t['prompt'] ?? ''}'.trim();
  final options = [
    for (final o in (t['options'] is List ? t['options'] as List : const []))
      '$o'.trim(),
  ];
  if (prompt.isEmpty || options.length < 2 || options.length > 6) return null;
  if (options.any((o) => o.isEmpty) ||
      options.toSet().length != options.length) {
    return null;
  }
  if (q.correctIndex < 0 || q.correctIndex >= options.length) return null;
  return QuestionReel(
    questionId: q.id,
    moduleId: q.moduleId,
    lessonId: q.lessonId,
    prompt: prompt,
    options: options,
    correct: q.correctIndex,
    explanation: '${t['explanation'] ?? ''}'.trim(),
    language: code,
  );
}

/// 2 cards, 1 question, 2 cards, 1 question... (whatever is left at the
/// end), at most [reelsMaxItems].
List<Reel> mixReels(List<Reel> cards, List<Reel> questions) {
  final out = <Reel>[];
  var ci = 0, qi = 0;
  while ((ci < cards.length || qi < questions.length) &&
      out.length < reelsMaxItems) {
    for (var k = 0; k < 2 && ci < cards.length; k++) {
      out.add(cards[ci++]);
    }
    if (qi < questions.length) out.add(questions[qi++]);
  }
  return out.take(reelsMaxItems).toList();
}

int _daySeed(DateTime d) => d.year * 1000 + d.month * 40 + d.day;

/// Questions of the lessons the student opened (read or finished), in a
/// daily order (same day = same order, no reshuffle under the finger).
/// None opened: questions of [modules] already on the phone (the student's
/// own subjects), so a student who downloaded but did not open still gets
/// a feed.
Future<List<QuestionRow>> studiedQuestions(
  AppDatabase db, {
  DateTime? now,
  int limit = reelsMaxQuestions,
  Set<int> modules = const {},
}) async {
  final read = await db.select(db.readingPositions).get();
  final done = await (db.select(
    db.lessonProgress,
  )..where((t) => t.completed.equals(true))).get();
  final lessons = {
    for (final r in read) r.lessonId,
    for (final d in done) d.lessonId,
  };
  final List<QuestionRow> rows;
  if (lessons.isNotEmpty) {
    rows = await (db.select(
      db.questions,
    )..where((t) => t.lessonId.isIn(lessons))).get();
  } else if (modules.isNotEmpty) {
    rows =
        await (db.select(db.questions)
              ..where((t) => t.moduleId.isIn(modules))
              ..limit(400))
            .get();
  } else {
    return const [];
  }
  rows.shuffle(math.Random(_daySeed(now ?? DateTime.now())));
  return rows.take(limit * 3).toList();
}

/// The phone's own feed (works offline).
class LocalReelFeedSource implements ReelFeedSource {
  LocalReelFeedSource(this._ref);

  final Ref _ref;

  @override
  Future<List<Reel>> load(String lang) async {
    if (!_ref.read(isSignedInProvider)) return const [];
    final feed = await _ref.read(feedProvider.future);
    final cards = <Reel>[for (final c in feed) ?reelFromCard(c, lang)];
    final modules = <int>{
      for (final m in _ref.read(visibleModulesProvider).value ?? const []) m.id,
    };
    final db = _ref.read(appDatabaseProvider);
    final questions = <Reel>[];
    for (final q in await studiedQuestions(db, modules: modules)) {
      final item = reelFromQuestion(q, lang);
      if (item != null) questions.add(item);
      if (questions.length >= reelsMaxQuestions) break;
    }
    return mixReels(cards, questions);
  }
}

/// Swap this for a server-ordered feed later (same interface).
final reelFeedSourceProvider = Provider<ReelFeedSource>(
  LocalReelFeedSource.new,
);

/// Today's feed in the app language, read once while the Reels tab is
/// alive (no reshuffle while the student swipes). Videos are dropped until the
/// player exists.
final reelsProvider = FutureProvider.autoDispose.family<List<Reel>, String>((
  ref,
  lang,
) async {
  ref.watch(isSignedInProvider);
  final all = await ref.watch(reelFeedSourceProvider).load(lang);
  return [
    for (final r in all)
      if (r is! VideoReel || reelsVideosEnabled) r,
  ];
});

/// A deck opened for one subject or one chapter (Study «Swipe cards»,
/// «Lock it in» after a game / lesson, the resume bar). [lessons] empty =
/// the whole subject.
class ReelScope {
  const ReelScope({required this.moduleId, this.lessons = const []});

  final int moduleId;
  final List<int> lessons;

  /// /reels?module=..&lessons=1,2 (null = the daily feed).
  static ReelScope? fromQuery(Map<String, String> q) {
    final m = int.tryParse(q['module'] ?? '');
    if (m == null || m <= 0) return null;
    final ls = [
      for (final s in (q['lessons'] ?? '').split(','))
        ?int.tryParse(s.trim()),
    ];
    return ReelScope(moduleId: m, lessons: ls);
  }

  /// The route that opens this deck (at card [start]).
  String route({int start = 0}) {
    final q = <String, String>{
      'module': '$moduleId',
      if (lessons.isNotEmpty) 'lessons': lessons.join(','),
      if (start > 0) 'start': '$start',
    };
    return Uri(path: '/reels', queryParameters: q).toString();
  }

  @override
  bool operator ==(Object other) =>
      other is ReelScope &&
      other.moduleId == moduleId &&
      other.lessons.length == lessons.length &&
      Iterable<int>.generate(
        lessons.length,
      ).every((i) => other.lessons[i] == lessons[i]);

  @override
  int get hashCode => Object.hash(moduleId, Object.hashAll(lessons));
}

/// The cards + questions of one subject / chapter stored on the phone (all
/// of its cards, not only today's due ones), in a daily order. Same mix
/// and limits as the daily feed; offline; nothing invented.
Future<List<Reel>> loadScopedReels(
  AppDatabase db,
  ReelScope scope,
  String lang, {
  DateTime? now,
}) async {
  final cardsQ = db.select(db.cards)
    ..where(
      (t) => scope.lessons.isEmpty
          ? t.moduleId.equals(scope.moduleId)
          : t.lessonId.isIn(scope.lessons),
    )
    ..limit(400);
  final questionsQ = db.select(db.questions)
    ..where(
      (t) => scope.lessons.isEmpty
          ? t.moduleId.equals(scope.moduleId)
          : t.lessonId.isIn(scope.lessons),
    )
    ..limit(400);
  final seed = _daySeed(now ?? DateTime.now());
  final cardRows = (await cardsQ.get())..shuffle(math.Random(seed));
  final questionRows = (await questionsQ.get())
    ..shuffle(math.Random(seed + 1));
  final cards = <Reel>[];
  for (final c in cardRows) {
    final item = reelFromCardRow(c, lang);
    if (item != null) cards.add(item);
    if (cards.length >= reelsMaxItems) break;
  }
  final questions = <Reel>[];
  for (final q in questionRows) {
    final item = reelFromQuestion(q, lang);
    if (item != null) questions.add(item);
    if (questions.length >= reelsMaxQuestions) break;
  }
  return mixReels(cards, questions);
}

/// A flash card reel straight from a stored card row.
FlashReel? reelFromCardRow(CardRow c, String lang) {
  final i18n = _decode(c.i18nJson);
  final code = pickLanguage(i18n.keys, lang);
  final t = _map(i18n[code]);
  if (t['figure'] != null) return null;
  final front = '${t['front'] ?? ''}'.trim();
  final back = '${t['back'] ?? ''}'.trim();
  if (front.isEmpty || back.isEmpty) return null;
  return FlashReel(
    cardId: c.id,
    moduleId: c.moduleId,
    lessonId: c.lessonId,
    front: front,
    back: back,
    language: code,
  );
}

/// One subject / chapter deck in the app language (videos dropped).
final scopedReelsProvider = FutureProvider.autoDispose
    .family<List<Reel>, (String, ReelScope)>((ref, key) async {
      final (lang, scope) = key;
      final all = await loadScopedReels(
        ref.watch(appDatabaseProvider),
        scope,
        lang,
      );
      return [
        for (final r in all)
          if (r is! VideoReel || reelsVideosEnabled) r,
      ];
    });
