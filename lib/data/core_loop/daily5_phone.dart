import 'dart:convert';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../lessons/lesson_content.dart' show pickLanguage;

/// The very last resort of «تحدي اليوم»: no file of today, no older one, no
/// starter file. 5 questions of the lessons already on this phone (the
/// student's own subjects only), in the shape of a Daily 5 file.
/// The first questions of the lessons, one subject after the other; [day]
/// moves the start so two days are not the same. Never a question with a
/// figure (the Daily 5 card draws none). null = fewer than 3 found.
Future<Map<String, Object?>?> daily5FromPhone(AppDatabase db, String day) async {
  final modules = await (db.select(db.modules)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
  if (modules.isEmpty) return null;
  final n = DateTime.parse('${day}T00:00:00Z').millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  final perModule = <List<Map<String, Object?>>>[];
  for (var i = 0; i < modules.length && perModule.length < 5; i++) {
    final id = modules[(i + n) % modules.length].id;
    var found = await _ofModule(db, id, n);
    // a subject whose only stored lessons are Content V2 rows (-id)
    if (found.isEmpty) found = await _ofModule(db, -id, n);
    if (found.isNotEmpty) perModule.add(found);
  }
  final out = <Map<String, Object?>>[];
  for (var round = 0; round < 5 && out.length < 5; round++) {
    for (final list in perModule) {
      if (round < list.length && out.length < 5) out.add(list[round]);
    }
  }
  return out.length < 3 ? null : {'day': day, 'from': 'phone', 'questions': out};
}

const _langs = ['ar', 'fr', 'en'];

/// Up to 5 good questions of one stored module.
Future<List<Map<String, Object?>>> _ofModule(AppDatabase db, int moduleId, int day) async {
  // position 0 of every lesson first; a small read, never the whole subject
  final rows = await (db.select(db.questions)
        ..where((t) => t.moduleId.equals(moduleId))
        ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.id)])
        ..limit(40))
      .get();
  if (rows.isEmpty) return const [];
  final lessonIds = {for (final r in rows) r.lessonId};
  final lessons = {
    for (final l in await (db.select(db.lessons)..where((t) => t.id.isIn(lessonIds))).get()) l.id: _json(l.i18nJson),
  };
  final meta = {
    for (final r in await (db.select(db.keyValues)..where((t) => t.name.isIn([for (final l in lessonIds) 'meta:$l'])))
        .get())
      int.parse(r.name.substring(5)): _json(_json(r.value)['q']),
  };
  final out = <Map<String, Object?>>[];
  for (var i = 0; i < rows.length && out.length < 5; i++) {
    final row = rows[(i + day) % rows.length];
    final shared = _json(meta[row.lessonId]?['${row.id}']);
    if (shared['figure'] != null || shared['option_figures'] != null) continue;
    final i18n = _json(row.i18nJson);
    if (i18n.isEmpty) continue;
    final texts = {for (final l in _langs) l: _text(_json(i18n[pickLanguage(i18n.keys, l)]), row.correctIndex)};
    if (texts.values.any((t) => t == null)) continue;
    final title = lessons[row.lessonId] ?? const <String, dynamic>{};
    out.add({
      'id': 'q:${row.id}',
      'question_id': row.id,
      'lesson_id': row.lessonId,
      'subject': _subject(moduleId.abs()),
      'correct': row.correctIndex,
      // shown as stored: the answer sent to the server is the same index
      'option_order': [for (var o = 0; o < (texts['ar']!['options']! as List).length; o++) o],
      if (title.isNotEmpty)
        'lesson_title': {for (final l in _langs) l: '${_json(title[pickLanguage(title.keys, l)])['title'] ?? ''}'},
      ...texts,
    });
  }
  return out;
}

/// The Daily 5 text of one language, or null when it is not a clean question.
Map<String, Object?>? _text(Map<String, dynamic> t, int correct) {
  if (t['figure'] != null || t['option_figures'] != null) return null;
  final prompt = '${t['prompt'] ?? ''}'.trim();
  final options = [for (final o in (t['options'] is List ? t['options'] as List : const [])) '$o'.trim()];
  if (prompt.isEmpty || prompt.length > 300) return null;
  if (options.length < 2 || options.length > 6 || correct < 0 || correct >= options.length) return null;
  if (options.any((o) => o.isEmpty || o.length > 160) || options.toSet().length != options.length) return null;
  return {'prompt': prompt, 'options': options, 'solution': '${t['explanation'] ?? ''}'};
}

/// The file's subject names (daily5FromJson).
String _subject(int moduleId) => switch (moduleId) {
  3001 || 3011 => 'svt',
  3002 || 3012 => 'physics',
  3003 || 3013 => 'chemistry',
  3004 || 3014 || 3015 || 3023 || 3027 => 'math',
  3005 || 3029 => 'hg',
  3006 || 3020 || 3026 => 'philo',
  3007 || 3030 => 'eng',
  3008 || 3025 => 'arabic',
  3009 || 3031 => 'french',
  _ => 'general',
};

Map<String, dynamic> _json(Object? v) {
  if (v is Map) return v.cast<String, dynamic>();
  if (v is! String || v.isEmpty) return const {};
  try {
    final d = jsonDecode(v);
    return d is Map ? d.cast<String, dynamic>() : const {};
  } on FormatException {
    return const {};
  }
}
