import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';

import '../../core/json/json_isolate.dart';
import '../../render/figure_block.dart' show isSafeSvg;
import '../../ui/fhemt/models.dart' show asMap, asMaps;
import '../db/app_database.dart';

/// Practice of the subjects that exist in Content V2 only (no V1 practice
/// on the server for them): read from the V2 chapter files, shown in the
/// normal practice screens. The progress stays on this phone: the server
/// knows no id of these items, so their (negative) ids never go into the
/// outbox (see [isLocalAssessId]).
const v2AssessModules = {3009, 3015, 3016, 3017, 3018, 3019, 3020};

/// The French subject: its texts are French in every app language (the
/// English copy only describes them).
const _frenchOnly = {3009};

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
  '✅|النموذجي|التصحيح|المنتظر|official key|model answer|expected',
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
  if (_empty(steps) && _empty(answer)) return null;
  final fig = p['figure'];
  if (!_figureOk(fig)) return null;
  final ofQuestion = fig != null && !_isAnswerFigure(asMap(fig));
  return {
    'id': id,
    'prompt': p['prompt'],
    'hints': ?p['hints'],
    'solution_steps': ?steps,
    'final_answer': ?answer,
    if (fig != null) (ofQuestion ? 'prompt_figure' : 'figure'): fig,
  };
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
    if (ref is! String || ref.isEmpty) continue;
    final raw = asMaps(b['parts']);
    final parts = [for (final p in raw) ?_part(p)];
    final ids = {for (final p in parts) p['id']};
    if (parts.isEmpty || parts.length != raw.length || ids.length != raw.length)
      continue;
    if (_empty(b['title']) || _empty(b['statement']) || !_figureOk(b['figure']))
      continue;
    final langs = _languages(moduleId, [
      b['title'],
      b['statement'],
      for (final p in parts) ...[p['prompt'], p['final_answer']],
    ]);
    final id = v2AssessId(moduleId, chapter, 'practice', ref);
    if (langs.isEmpty || !seen.add(id)) continue;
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
      if (asMap(b['source'])['type'] != 'bac' &&
          _yearInTitle.hasMatch('${b['title']}'))
        'bac_style': true,
    });
  }
  return out;
}

/// What the phone keeps of it (key_values, wiped with the account's data).
class V2AssessStore {
  V2AssessStore(this._db);

  final AppDatabase _db;

  static String _items(int m, String chapter) => 'cv2:pr:$m:$chapter';
  static String _count(int m, String chapter) => 'cv2:prn:$m:$chapter';

  Future<String?> _get(String key) async => (await (_db.select(
    _db.keyValues,
  )..where((t) => t.name.equals(key))).getSingleOrNull())?.value;

  Future<void> _put(String key, Object? value) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion(name: Value(key), value: Value(jsonEncode(value))),
      );

  /// Keeps the practice of a chapter that was just downloaded.
  Future<List<Map<String, dynamic>>> savePractice(
    int moduleId,
    Map<String, dynamic> payload,
  ) async {
    final chapter = '${payload['chapter'] ?? ''}';
    final items = v2PracticeItems(moduleId, payload);
    await _db.transaction(() async {
      await _put(_items(moduleId, chapter), items);
      await _put(_count(moduleId, chapter), items.length);
    });
    return items;
  }

  /// null = this chapter was stored by an older app version: not known yet.
  Future<int?> practiceCount(int moduleId, String chapter) async =>
      int.tryParse(await _get(_count(moduleId, chapter)) ?? '');

  /// null = not known yet.
  Future<List<Map<String, dynamic>>?> practice(
    int moduleId,
    String chapter,
  ) async {
    final raw = await _get(_items(moduleId, chapter));
    if (raw == null) return null;
    try {
      return asMaps(await decodeJsonText(raw));
    } on FormatException {
      return null;
    }
  }

  /// The module is not V2 any more here: the texts go, the student's own
  /// progress stays.
  Future<void> forget(int moduleId) =>
      (_db.delete(_db.keyValues)..where(
            (t) =>
                t.name.like('cv2:pr:$moduleId:%') |
                t.name.like('cv2:prn:$moduleId:%'),
          ))
          .go();
}
