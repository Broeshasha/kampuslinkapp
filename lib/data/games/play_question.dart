import 'dart:convert';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../lessons/figures.dart' show figureMap, pickFigure;
import '../lessons/lesson_content.dart' show pickLanguage;
import 'figure_check.dart';
import 'duel_pool.dart';

/// One real question of a game level, in one language. Built from a
/// reviewed duel pool entry (or a lesson's own quiz question) - never
/// written by the app.
class PlayQuestion {
  const PlayQuestion({
    required this.id,
    required this.kind,
    required this.level,
    required this.prompt,
    required this.options,
    required this.correct,
    this.solution = '',
    this.chapterRef = '',
    this.lessonId,
    this.lessonTitle,
    this.bacYear,
    this.hasFigure = false,
    this.figure,
    this.optionFigures = false,
    this.points = 100,
    this.poolTimer = 30,
    this.concept,
  });

  /// The pool id ("q:5302") or `q:<question id>` for lesson questions:
  /// the same question has the same id everywhere (seen once = seen).
  final String id;
  final String kind;
  final int level;
  final String prompt;
  final List<String> options;
  final int correct;
  final String solution;
  final String chapterRef;
  final int? lessonId;
  final String? lessonTitle;

  /// Year of the real bac exam (null = not a bac item).
  final int? bacYear;
  final bool hasFigure;

  /// The question's figure (shape of lib/data/lessons/figures.dart), drawn
  /// on top of the question when [figureReadable] says it reads on 360x640.
  final Map<String, dynamic>? figure;

  /// Figures inside the options: never in games (too small to read).
  final bool optionFigures;
  final int points, poolTimer;

  /// Concept tag of the content (same concept in several forms).
  final String? concept;

  /// Words of the question + options (reading time of the smart timer).
  int get words =>
      wordCount(prompt) + options.fold(0, (a, o) => a + wordCount(o));
}

/// Words in [s] (spaces; maths counts as one word per token).
int wordCount(String s) =>
    s.trim().isEmpty ? 0 : s.trim().split(RegExp(r'\s+')).length;

/// The checks of tools/daily5/pick_daily5.py `check()`: a question that
/// fails one is never shown.
bool playable(PlayQuestion q) {
  // founder rule: only figures readable on a 360x640 phone (one check)
  if (q.optionFigures) return false;
  if (q.hasFigure && !figureReadable(q.figure)) return false;
  // the game draws SVG figures (CompactFigure); a readable raster photo
  // stays in the lesson until the game can draw it
  if (q.hasFigure && figureHeightAt(q.figure, figureDrawWidth) == null) return false;
  final opts = q.options;
  if (opts.length < 2 || opts.length > 6) return false;
  if (q.correct < 0 || q.correct >= opts.length) return false;
  if (opts.any((o) => o.trim().isEmpty)) return false;
  if ({for (final o in opts) o.trim()}.length != opts.length) return false;
  if (q.prompt.trim().isEmpty) return false;
  return true;
}

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

Map<String, dynamic> _decode(String? json) {
  if (json == null || json.isEmpty) return const {};
  try {
    return _map(jsonDecode(json));
  } on FormatException {
    return const {};
  }
}

/// A card back is "answer\nexplanation": the option is the first line.
String cardAnswer(String back) => back.split('\n').first.trim();

/// The text of [v] (a String or {lang: text}) in [lang].
String _textIn(Object? v, String lang) {
  if (v is String) return v;
  if (v is! Map || v.isEmpty) return '';
  final l = pickLanguage(v.keys.map((k) => '$k'), lang);
  return '${v[l] ?? ''}';
}

/// Turns pool entries into questions from what is stored on the phone
/// (lessons, cards, carousel sets of one module). Built once per module.
class PoolResolver {
  PoolResolver._(
    this._questions,
    this._cards,
    this._sets,
    this._lessons,
    this._meta,
  );

  final Map<int, QuestionRow> _questions;
  final Map<int, CardRow> _cards;
  final Map<int, Map<String, dynamic>> _sets;
  final Map<int, LessonRow> _lessons;
  final Map<int, Map<String, dynamic>> _meta;

  static Future<PoolResolver> load(AppDatabase db, int moduleId) async {
    final qs = await (db.select(
      db.questions,
    )..where((t) => t.moduleId.equals(moduleId))).get();
    final cs = await (db.select(
      db.cards,
    )..where((t) => t.moduleId.equals(moduleId))).get();
    final ls =
        await (db.select(db.lessons)
              ..where((t) => t.moduleId.equals(moduleId))
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    final kv = await (db.select(db.keyValues)
          ..where(
            (t) =>
                t.name.equals('sets:$moduleId') |
                t.name.isIn([for (final l in ls) 'meta:${l.id}']),
          ))
        .get();
    final sets = <int, Map<String, dynamic>>{};
    final meta = <int, Map<String, dynamic>>{};
    for (final row in kv) {
      if (row.name == 'sets:$moduleId') {
        try {
          final v = jsonDecode(row.value);
          for (final s in (v is List ? v : const [])) {
            final m = _map(s);
            final id = m['id'];
            if (id is num) sets[id.toInt()] = m;
          }
        } on FormatException {
          // no sets
        }
      } else {
        final id = int.tryParse(row.name.substring(5));
        if (id != null) meta[id] = _decode(row.value);
      }
    }
    return PoolResolver._(
      {for (final q in qs) q.id: q},
      {for (final c in cs) c.id: c},
      sets,
      {for (final l in ls) l.id: l},
      meta,
    );
  }

  /// Lessons of the module in reading order.
  List<LessonRow> get lessons {
    final out = _lessons.values.toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    return out;
  }

  /// "chapter_02" of a lesson (from its unit), or ''.
  String chapterOf(LessonRow l) => '${_decode(l.unitJson)['ref'] ?? ''}';

  /// Chapter number and title in [lang] (from the first lesson of it).
  ({int? number, String title}) chapterInfo(String ref, String lang) {
    for (final l in lessons) {
      final u = _decode(l.unitJson);
      if ('${u['ref'] ?? ''}' == ref) {
        final n = u['number'];
        return (
          number: n is num ? n.toInt() : null,
          title: _textIn(u['title'], lang),
        );
      }
    }
    final m = RegExp(r'(\d+)$').firstMatch(ref);
    return (number: m == null ? null : int.parse(m.group(1)!), title: '');
  }

  String lessonTitle(int lessonId, String lang) {
    final l = _lessons[lessonId];
    if (l == null) return '';
    final i18n = _decode(l.i18nJson);
    final t = _map(i18n[pickLanguage(i18n.keys, lang, source: l.sourceLang)]);
    return '${t['title'] ?? ''}';
  }

  PlayQuestion? _quiz(
    int questionId,
    String lang, {
    DuelEntry? entry,
  }) {
    final row = _questions[questionId];
    if (row == null) return null;
    final i18n = _decode(row.i18nJson);
    final t = _map(i18n[pickLanguage(i18n.keys, lang)]);
    final shared = _map(_map(_meta[row.lessonId]?['q'])['$questionId']);
    final options = [
      for (final o in (t['options'] is List ? t['options'] as List : const []))
        '$o',
    ];
    final optFigures = t['option_figures'] ?? shared['option_figures'];
    final figureMap = pickFigure(text: t, shared: shared['figure']);
    final figure =
        t['figure'] != null ||
        shared['figure'] != null ||
        (optFigures is List && optFigures.any((f) => f != null));
    final lesson = _lessons[row.lessonId];
    return PlayQuestion(
      id: entry?.id ?? 'q:$questionId',
      kind: entry?.kind ?? 'recall',
      level: entry?.level ?? 1,
      prompt: '${t['prompt'] ?? ''}',
      options: options,
      correct: row.correctIndex,
      solution: '${t['explanation'] ?? ''}',
      chapterRef: entry?.chapterRef ?? (lesson == null ? '' : chapterOf(lesson)),
      lessonId: row.lessonId,
      lessonTitle: lessonTitle(row.lessonId, lang),
      bacYear: entry?.bac,
      hasFigure: figure,
      figure: figureMap,
      optionFigures: optFigures is List && optFigures.any((f) => f != null),
      points: entry?.points ?? 100,
      poolTimer: entry?.timer ?? 30,
      concept: shared['concept'] is String ? shared['concept'] as String : null,
    );
  }

  PlayQuestion? resolve(DuelEntry e, String lang) {
    final q = switch (e.src) {
      'quiz' => e.questionId == null ? null : _quiz(e.questionId!, lang, entry: e),
      'set' => _set(e, lang),
      'card' => _card(e, lang),
      _ => null,
    };
    return q != null && playable(q) ? q : null;
  }

  PlayQuestion? _set(DuelEntry e, String lang) {
    final set = _sets[e.setId];
    if (set == null) return null;
    final slides = set['slides'] is List ? set['slides'] as List : const [];
    final slide = slides.map(_map).where((s) => s['id'] == e.slideId).firstOrNull;
    if (slide == null) return null;
    final options = [
      for (final o in (slide['options'] is List ? slide['options'] as List : const []))
        _textIn(o, lang),
    ];
    final ci = slide['correct_index'];
    final lessonId = set['lesson_id'] is num ? (set['lesson_id'] as num).toInt() : null;
    return PlayQuestion(
      id: e.id,
      kind: e.kind,
      level: e.level,
      prompt: _textIn(slide['prompt'], lang),
      options: options,
      correct: ci is num ? ci.toInt() : (e.correct ?? -1),
      solution: _textIn(slide['explanation'], lang),
      chapterRef: e.chapterRef,
      lessonId: lessonId,
      lessonTitle: lessonId == null ? _textIn(set['title'], lang) : lessonTitle(lessonId, lang),
      bacYear: e.bac,
      hasFigure: slide['figure'] != null,
      figure: figureMap(slide['figure']),
      points: e.points,
      poolTimer: e.timer,
      concept: set['concept'] is String ? set['concept'] as String : null,
    );
  }

  PlayQuestion? _card(DuelEntry e, String lang) {
    final main = _cards[e.cardId];
    if (main == null || e.optionCards.isEmpty) return null;
    Map<String, dynamic> text(CardRow c) {
      final i18n = _decode(c.i18nJson);
      return _map(i18n[pickLanguage(i18n.keys, lang)]);
    }

    final options = <String>[];
    for (final id in e.optionCards) {
      final c = _cards[id];
      if (c == null) return null;
      options.add(cardAnswer('${text(c)['back'] ?? ''}'));
    }
    final shared = _map(_map(_meta[main.lessonId]?['c'])['${main.id}']);
    final t = text(main);
    return PlayQuestion(
      id: e.id,
      kind: e.kind,
      level: e.level,
      prompt: '${t['front'] ?? ''}',
      options: options,
      correct: e.correct ?? -1,
      solution: '${t['back'] ?? ''}',
      chapterRef: e.chapterRef,
      lessonId: main.lessonId,
      lessonTitle: lessonTitle(main.lessonId, lang),
      bacYear: e.bac,
      hasFigure: t['figure'] != null || shared['figure'] != null,
      figure: pickFigure(text: t, shared: shared['figure']),
      points: e.points,
      poolTimer: e.timer,
      concept: shared['concept'] is String ? shared['concept'] as String : null,
    );
  }

  /// A lesson's own quiz questions (the episode game when the pool has
  /// too few of them).
  List<PlayQuestion> lessonQuestions(int lessonId, String lang) {
    final rows = _questions.values.where((q) => q.lessonId == lessonId).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    return [
      for (final r in rows)
        if (_quiz(r.id, lang) case final q? when playable(q)) q,
    ];
  }

  /// The flash cards of a lesson: (front, back) in [lang], no figures.
  List<({String front, String back})> lessonCards(int lessonId, String lang) => [
    for (final c in lessonCardsWithIds(lessonId, lang)) (front: c.front, back: c.back),
  ];

  /// [lessonCards] with each card's id («Report a mistake» on a card).
  List<({int id, String front, String back})> lessonCardsWithIds(int lessonId, String lang) {
    final rows = _cards.values.where((c) => c.lessonId == lessonId).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final out = <({int id, String front, String back})>[];
    for (final c in rows) {
      final i18n = _decode(c.i18nJson);
      final t = _map(i18n[pickLanguage(i18n.keys, lang)]);
      final shared = _map(_map(_meta[c.lessonId]?['c'])['${c.id}']);
      if (t['figure'] != null || shared['figure'] != null) continue;
      final front = '${t['front'] ?? ''}'.trim();
      final back = '${t['back'] ?? ''}'.trim();
      if (front.isEmpty || back.isEmpty) continue;
      out.add((id: c.id, front: front, back: back));
    }
    return out;
  }
}
