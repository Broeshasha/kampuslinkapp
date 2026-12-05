import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show isSignedInProvider;
import '../../ui/fhemt/reels/reels_models.dart';
import '../../ui/fhemt/tokens.dart' show subjectForModule;
import '../db/app_database.dart';
import '../learning/feed_repository.dart' show FeedCard;
import '../learning/learning_providers.dart' show feedProvider;
import '../lessons/lesson_content.dart' show pickLanguage;
import '../providers.dart';

/// Reels without videos (founder, build 15): a vertical feed of REAL
/// content already on the phone - today's flash cards (the old Home feed:
/// due + new) mixed with quiz questions of the lessons the student opened.
/// Works offline (the phone's own copy). No counts, nothing invented.
/// Empty list = the page shows a friendly card that leads to Study.
const reelsMaxItems = 30;

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

Map<String, dynamic> _decode(String json) {
  try {
    return _map(jsonDecode(json));
  } on FormatException {
    return const {};
  }
}

/// A flash card item, or null (figure / empty text: not readable here).
ReelItem? reelFromCard(FeedCard c, String lang) {
  final i18n = _decode(c.card.i18nJson);
  final t = _map(i18n[pickLanguage(i18n.keys, lang)]);
  if (t['figure'] != null) return null;
  final front = '${t['front'] ?? ''}'.trim();
  final back = '${t['back'] ?? ''}'.trim();
  if (front.isEmpty || back.isEmpty) return null;
  return ReelItem(
    id: 'c:${c.card.id}',
    kind: ReelKind.flash,
    subject: subjectForModule(c.module.id),
    data: {'front': front, 'back': back},
  );
}

/// A quiz item from a lesson question, or null when it cannot be played
/// as text (figure, option figures, bad options).
ReelItem? reelFromQuestion(QuestionRow q, String lang) {
  final i18n = _decode(q.i18nJson);
  final t = _map(i18n[pickLanguage(i18n.keys, lang)]);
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
  return ReelItem(
    id: 'q:${q.id}',
    kind: ReelKind.quiz,
    subject: subjectForModule(q.moduleId),
    data: {
      'question': prompt,
      'options': options,
      'correct': q.correctIndex,
      'solution': '${t['explanation'] ?? ''}',
    },
  );
}

/// 2 cards, 1 question, 2 cards, 1 question... (whatever is left at the end).
List<ReelItem> mixReels(List<ReelItem> cards, List<ReelItem> quizzes) {
  final out = <ReelItem>[];
  var ci = 0, qi = 0;
  while ((ci < cards.length || qi < quizzes.length) &&
      out.length < reelsMaxItems) {
    for (var k = 0; k < 2 && ci < cards.length; k++) {
      out.add(cards[ci++]);
    }
    if (qi < quizzes.length) out.add(quizzes[qi++]);
  }
  return out.take(reelsMaxItems).toList();
}

/// Questions of the lessons the student opened (read or finished), in a
/// daily order (same day = same order, no reshuffle under the finger).
Future<List<QuestionRow>> studiedQuestions(
  AppDatabase db, {
  DateTime? now,
  int limit = 12,
}) async {
  final read = await db.select(db.readingPositions).get();
  final done = await (db.select(
    db.lessonProgress,
  )..where((t) => t.completed.equals(true))).get();
  final lessons = {
    for (final r in read) r.lessonId,
    for (final d in done) d.lessonId,
  };
  if (lessons.isEmpty) return const [];
  final rows = await (db.select(
    db.questions,
  )..where((t) => t.lessonId.isIn(lessons))).get();
  final day = (now ?? DateTime.now());
  final seed = day.year * 1000 + day.month * 40 + day.day;
  rows.shuffle(math.Random(seed));
  return rows.take(limit * 3).toList();
}

final reelsProvider = FutureProvider.family<List<ReelItem>, String>((
  ref,
  lang,
) async {
  if (!ref.watch(isSignedInProvider)) return const [];
  final feed = await ref.watch(feedProvider.future);
  final cards = [for (final c in feed) ?reelFromCard(c, lang)];
  final db = ref.watch(appDatabaseProvider);
  final quizzes = <ReelItem>[];
  for (final q in await studiedQuestions(db)) {
    final item = reelFromQuestion(q, lang);
    if (item != null) quizzes.add(item);
    if (quizzes.length >= 12) break;
  }
  return mixReels(cards, quizzes);
});
