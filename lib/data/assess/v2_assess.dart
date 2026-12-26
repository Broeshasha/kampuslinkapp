import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;

import '../../core/json/json_isolate.dart';
import '../../render/figure_block.dart' show isSafeSvg;
import '../../ui/fhemt/models.dart' show asMap, asMaps;
import '../db/app_database.dart';

/// Practice and exam papers of the subjects that exist in Content V2 only
/// (the server has no V1 ones for them): read from the V2 files, shown in the
/// normal practice and exam screens. The progress stays on this phone: the server
/// knows no id of these items, so their (negative) ids never go into the
/// outbox (see [isLocalAssessId]).
const v2AssessModules = {3009, 3015, 3016, 3017, 3018, 3019, 3020};

/// 3025 and later (LP): every subject imported from now on is V2 only.
bool usesV2Assess(int moduleId) =>
    v2AssessModules.contains(moduleId) || moduleId >= 3025;

/// The French subjects: their texts are French in every app language (the
/// English copy only describes them).
const _frenchOnly = {3009, 3031};

/// A practice item / paper known to this phone only.
bool isLocalAssessId(int id) => id < 0;

/// Always negative (server ids are positive), and the same after every
/// content update: made from the module, the chapter and the item's own
/// ref, never from its position. 48 bits.
int v2AssessId(int moduleId, String chapter, String kind, String ref) {
  final b = sha256.convert(utf8.encode('$moduleId|$chapter|$kind|$ref')).bytes;
  var n = 0;
  for (var i = 0; i < 6; i++) {
    n = n * 256 + b[i];
  }
  return -n - 1;
}

const _langs = ['fr', 'ar', 'en']; // the order of pickText

bool _has(Object? v, String lang) {
  if (v is String) return v.trim().isNotEmpty;
  if (v is num) return true;
  final t = v is Map ? v[lang] : null;
  return t is String && t.trim().isNotEmpty;
}

bool _empty(Object? v) =>
    v == null ||
    (v is String && v.trim().isEmpty) ||
    (v is List && v.isEmpty) ||
    (v is Map && !_langs.any((l) => _has(v, l)));

/// No figure, or one the app can really draw.
bool _figureOk(Object? f) {
  if (f == null) return true;
  final a = f is Map ? f['asset'] : null;
  return a is Map && a['svg'] is String && isSafeSvg(a['svg'] as String);
}

final _keyCaption = RegExp(
  r'✅|النموذجي|التصحيح|المنتظر|\(الإجابة\)|official key|model answer|expected|\bsolution\b|\(الحل\)',
  caseSensitive: false,
);

/// A part's drawing is nearly always the answer key (its caption says so);
/// the others are documents of the question itself.
bool _isAnswerFigure(Map<String, dynamic> f) =>
    _keyCaption.hasMatch('${f['caption']}');

/// One part, or null when something is missing (then the whole item goes).
Map<String, dynamic>? _part(Map<String, dynamic> p) {
  final id = '${p['id'] ?? ''}';
  final steps = p['solution_steps'], answer = p['final_answer'];
  if (id.isEmpty || _empty(p['prompt'])) return null;
  final fig = p['figure'];
  if (!_figureOk(fig)) return null;
  final key = fig == null || !_isAnswerFigure(asMap(fig)) ? null : fig;
  if (_empty(steps) && _empty(answer) && key == null) return null;
  return {
    'id': id,
    'label': ?p['number'],
    'points': ?p['points'],
    'prompt': p['prompt'],
    'hints': ?p['hints'],
    'solution_steps': ?steps,
    'final_answer': ?answer,
    'marking': ?p['marking'],
    'figure': ?key,
    'prompt_figure': ?(key == null ? fig : null),
  };
}

/// Every part of [raw], or null when one is incomplete or doubled.
List<Map<String, dynamic>>? _parts(Object? raw) {
  final all = asMaps(raw);
  final out = [for (final p in all) ?_part(p)];
  final ids = {for (final p in out) p['id']};
  return out.isEmpty || out.length != all.length || ids.length != all.length
      ? null
      : out;
}

/// The languages every text of the item has.
List<String> _languages(int moduleId, Iterable<Object?> texts) => [
  for (final l in _frenchOnly.contains(moduleId) ? const ['fr'] : _langs)
    if (texts.every((t) => _empty(t) || _has(t, l))) l,
];

final _yearInTitle = RegExp(r'20[0-3][0-9]');

/// The practice of one V2 chapter payload as the practice screens read it
/// (contract file 15). An item with a missing text, answer or drawing is
/// left out: never shown half.
List<Map<String, dynamic>> v2PracticeItems(
  int moduleId,
  Map<String, dynamic> payload,
) {
  final chapter = '${payload['chapter'] ?? ''}';
  final out = <Map<String, dynamic>>[];
  final seen = <int>{};
  for (final i in asMaps(payload['items'])) {
    if (i['kind'] != 'practice') continue;
    final ref = i['ref'], b = asMap(i['body']);
    final parts = _parts(b['parts']);
    if (ref is! String || ref.isEmpty || parts == null) continue;
    if (_empty(b['title']) || _empty(b['statement'])) continue;
    if (!_figureOk(b['figure'])) continue;
    final langs = _languages(moduleId, [
      b['title'],
      b['statement'],
      for (final p in parts) ...[p['prompt'], p['final_answer']],
    ]);
    final id = v2AssessId(moduleId, chapter, 'practice', ref);
    if (langs.isEmpty || !seen.add(id)) continue;
    final original = asMap(b['source'])['type'] != 'bac';
    out.add({
      'id': id,
      'ref': ref,
      'chapter_ref': chapter,
      'unit_number': b['unit_number'],
      'position': i['position'],
      'difficulty': ?b['difficulty'],
      'title': b['title'],
      'statement': b['statement'],
      'figure': ?b['figure'],
      'table': ?b['table'],
      'parts': parts,
      'content_langs': langs,
      // a reworded exercise that names a bac year in its title
      if (original && _yearInTitle.hasMatch('${b['title']}')) 'bac_style': true,
    });
  }
  return out;
}

double _points(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// The exam papers of the "exams" file as the exam screens read them. A
/// paper is shown whole or not at all: every exercise and part complete,
/// and the points of its parts give the full 20.
List<Map<String, dynamic>> v2ExamPapers(
  int moduleId,
  Map<String, dynamic> payload,
) {
  final chapter = '${payload['chapter'] ?? ''}';
  final out = <Map<String, dynamic>>[];
  final seen = <int>{};
  for (final i in asMaps(payload['items'])) {
    if (i['kind'] != 'exam') continue;
    final ref = i['ref'], b = asMap(i['body']);
    if (ref is! String || ref.isEmpty || _empty(b['title'])) continue;
    final minutes = b['duration_min'];
    if (minutes is! num || minutes <= 0) continue;
    final raw = asMaps(b['exercises']);
    final exercises = <Map<String, dynamic>>[];
    for (final e in raw) {
      final parts = _parts(e['parts']);
      final extra = asMaps(e['figures_extra']);
      if (parts == null || '${e['id'] ?? ''}'.isEmpty) break;
      if (_empty(e['statement']) && _empty(e['title'])) break;
      if (!_figureOk(e['figure']) || !extra.every(_figureOk)) break;
      exercises.add({
        'id': e['id'],
        'points': e['points'],
        'title': ?e['title'],
        'statement': ?e['statement'],
        'figure': ?e['figure'],
        if (extra.isNotEmpty) 'figures_extra': extra,
        'table': ?e['table'],
        'parts': parts,
      });
    }
    if (exercises.isEmpty || exercises.length != raw.length) continue;
    if ({for (final e in exercises) e['id']}.length != raw.length) continue;
    final total = _points(b['total_points']);
    var sum = 0.0;
    for (final e in exercises) {
      for (final p in asMaps(e['parts'])) {
        sum += _points(p['points']);
      }
    }
    if (total < 20 || (sum - total).abs() > 0.01) continue;
    final langs = _languages(moduleId, [
      b['title'],
      b['instructions'],
      for (final e in exercises) ...[
        e['title'],
        e['statement'],
        for (final p in asMaps(e['parts'])) ...[p['prompt'], p['final_answer']],
      ],
    ]);
    final id = v2AssessId(moduleId, chapter, 'exam', ref);
    if (langs.isEmpty || !seen.add(id)) continue;
    out.add({
      'id': id,
      'ref': ref,
      'module_id': moduleId,
      'position': i['position'],
      'title': b['title'],
      'instructions': ?b['instructions'],
      'duration_min': minutes,
      'total_points': total,
      'content_langs': langs,
      'exercises': exercises,
    });
  }
  return out;
}

/// What the list of papers needs (title, points of every part): the list
/// never reads the big papers themselves.
Map<String, dynamic> examRow(Map<String, dynamic> paper) => {
  ...paper,
  'exercises': [
    for (final e in asMaps(paper['exercises']))
      {
        'id': e['id'],
        'points': e['points'],
        'parts': [
          for (final p in asMaps(e['parts']))
            {'id': p['id'], 'points': p['points']},
        ],
      },
  ],
};

typedef _Job = (int, Map<String, dynamic>);

(String, int) _encodePractice(_Job job) {
  final items = v2PracticeItems(job.$1, job.$2);
  return (jsonEncode(items), items.length);
}

List<(Map<String, dynamic>, String)> _encodePapers(_Job job) => [
  for (final p in v2ExamPapers(job.$1, job.$2)) (examRow(p), jsonEncode(p)),
];

/// Checking and encoding megabytes of drawings: not on the screen's thread.
Future<R> _off<R>(R Function(_Job) f, _Job job) async {
  var drawings = 0;
  void count(Object? v) {
    if (v is Map) {
      for (final e in v.entries) {
        final x = e.value;
        if (e.key == 'svg' && x is String) {
          drawings += x.length;
        } else {
          count(x);
        }
      }
    } else if (v is List) {
      v.forEach(count);
    }
  }

  count(job.$2['items']);
  if (drawings < isolateJsonMinBytes) return f(job);
  return compute(f, job, debugLabel: 'v2-assess');
}

typedef V2Exams = ({int rev, String? file, List<Map<String, dynamic>> papers});

/// What the phone keeps of them (key_values, wiped with the account's data).
class V2AssessStore {
  V2AssessStore(this._db);

  final AppDatabase _db;

  static String _items(int m, String chapter) => 'cv2:pr:$m:$chapter';
  static String _count(int m, String chapter) => 'cv2:prn:$m:$chapter';
  static String _exams(int m) => 'cv2:ex:$m';
  static String _paper(int id) => 'cv2:exp:$id';

  Future<String?> _get(String key) async => (await (_db.select(
    _db.keyValues,
  )..where((t) => t.name.equals(key))).getSingleOrNull())?.value;

  Future<void> _put(String key, String value) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion(name: Value(key), value: Value(value)),
      );

  Future<Object?> _json(String key) async {
    final raw = await _get(key);
    if (raw == null) return null;
    try {
      return await decodeJsonText(raw);
    } on FormatException {
      return null;
    }
  }

  /// Keeps the practice of a chapter that was just downloaded.
  Future<void> savePractice(int moduleId, Map<String, dynamic> payload) async {
    final chapter = '${payload['chapter'] ?? ''}';
    final (items, count) = await _off(_encodePractice, (moduleId, payload));
    await _db.transaction(() async {
      await _put(_items(moduleId, chapter), items);
      await _put(_count(moduleId, chapter), '$count');
    });
  }

  /// null = this chapter was stored by an older app version: not known yet.
  Future<int?> practiceCount(int moduleId, String chapter) async =>
      int.tryParse(await _get(_count(moduleId, chapter)) ?? '');

  /// null = not known yet.
  Future<List<Map<String, dynamic>>?> practice(
    int moduleId,
    String chapter,
  ) async {
    final v = await _json(_items(moduleId, chapter));
    return v == null ? null : asMaps(v);
  }

  /// The papers' list; null = never downloaded.
  Future<V2Exams?> exams(int moduleId) async {
    final m = asMap(await _json(_exams(moduleId)));
    final rev = m['rev'], file = m['file'];
    if (rev is! int) return null;
    return (
      rev: rev,
      file: file is String ? file : null,
      papers: asMaps(m['papers']),
    );
  }

  Future<Map<String, dynamic>?> paper(int id) async {
    final v = await _json(_paper(id));
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  Future<void> _putExams(int moduleId, V2Exams e) => _put(
    _exams(moduleId),
    jsonEncode({'rev': e.rev, 'file': ?e.file, 'papers': e.papers}),
  );

  /// The same file under a new revision: nothing to download again.
  Future<void> sameExams(int moduleId, V2Exams old, int rev) =>
      _putExams(moduleId, (rev: rev, file: old.file, papers: old.papers));

  /// Replaces the module's papers, all or nothing.
  Future<List<Map<String, dynamic>>> saveExams(
    int moduleId,
    int rev,
    String? file,
    Map<String, dynamic> payload,
  ) async {
    final papers = await _off(_encodePapers, (moduleId, payload));
    final rows = [for (final p in papers) p.$1];
    await _db.transaction(() async {
      await _forgetExams(moduleId);
      for (final (row, text) in papers) {
        await _put(_paper(row['id'] as int), text);
      }
      await _putExams(moduleId, (rev: rev, file: file, papers: rows));
    });
    return rows;
  }

  Future<void> _forgetExams(int moduleId) async {
    final old = await exams(moduleId);
    final keys = [
      _exams(moduleId),
      for (final p in old?.papers ?? const <Map<String, dynamic>>[])
        if (p['id'] case final int id) _paper(id),
    ];
    await (_db.delete(_db.keyValues)..where((t) => t.name.isIn(keys))).go();
  }

  /// The module is not V2 any more here: the texts go, the student's own
  /// progress stays.
  Future<void> forget(int moduleId) => _db.transaction(() async {
    await _forgetExams(moduleId);
    await (_db.delete(_db.keyValues)..where(
          (t) =>
              t.name.like('cv2:pr:$moduleId:%') |
              t.name.like('cv2:prn:$moduleId:%'),
        ))
        .go();
  });
}
