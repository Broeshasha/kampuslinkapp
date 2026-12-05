import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../core/json/json_isolate.dart';
import '../../core/logging/logger.dart';
import '../content/content_source.dart' show cdnBaseUrl, CdnGet;
import '../db/app_database.dart';

/// One entry of a reviewed duel pool (the `duels` files listed per chapter
/// in each module's CDN manifest, written by the content pipeline). Ids
/// only: the text comes from the lessons / sets already on the phone
/// (same rules as tools/daily5/pick_daily5.py `resolve()`).
class DuelEntry {
  const DuelEntry({
    required this.id,
    required this.kind,
    required this.level,
    required this.src,
    required this.chapterRef,
    this.bac,
    this.lessonId,
    this.questionId,
    this.cardId,
    this.setId,
    this.slideId,
    this.optionCards = const [],
    this.correct,
    this.timer = 30,
    this.points = 100,
  });

  /// "q:5302", "c:3733", "s:689:s2".
  final String id;

  /// recall / short_calc / concept / boss (document = concept with a
  /// document; it usually has a figure and is skipped).
  final String kind;

  /// 1 easy .. 3 hard.
  final int level;

  /// quiz / set / card.
  final String src;
  final String chapterRef;

  /// The year of the REAL bac exam this item comes from (null = not one).
  final int? bac;
  final int? lessonId, questionId, cardId, setId;
  final String? slideId;
  final List<int> optionCards;
  final int? correct;

  /// The pool's own timer (seconds) and points.
  final int timer, points;

  static int? _intOrNull(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  /// null when the entry is not usable (not reviewed for duels, bad shape).
  static DuelEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['duel_ok'] == false) return null;
    final id = raw['id'];
    final src = raw['src'];
    if (id is! String || src is! String) return null;
    return DuelEntry(
      id: id,
      kind: '${raw['kind'] ?? 'recall'}',
      level: (_intOrNull(raw['level']) ?? 1).clamp(1, 3),
      src: src,
      chapterRef: '${raw['chapter_ref'] ?? ''}',
      bac: _intOrNull(raw['bac']),
      lessonId: _intOrNull(raw['lesson_id']),
      questionId: _intOrNull(raw['question_id']),
      cardId: _intOrNull(raw['card_id']),
      setId: _intOrNull(raw['set_id']),
      slideId: raw['slide_id'] is String ? raw['slide_id'] as String : null,
      optionCards: [
        for (final o in (raw['option_cards'] is List
            ? raw['option_cards'] as List
            : const []))
          ?_intOrNull(o),
      ],
      correct: _intOrNull(raw['correct']),
      timer: _intOrNull(raw['timer']) ?? 30,
      points: _intOrNull(raw['points']) ?? 100,
    );
  }

  /// Only what the app needs (kept small in the local database).
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'level': level,
    'src': src,
    'chapter_ref': chapterRef,
    'bac': ?bac,
    'lesson_id': ?lessonId,
    'question_id': ?questionId,
    'card_id': ?cardId,
    'set_id': ?setId,
    'slide_id': ?slideId,
    if (optionCards.isNotEmpty) 'option_cards': optionCards,
    'correct': ?correct,
    'timer': timer,
    'points': points,
  };
}

/// The duel pools of one module, by chapter ref, in the manifest's order.
class ModulePools {
  const ModulePools(this.chapters, {this.path});

  final Map<String, List<DuelEntry>> chapters;

  /// The manifest they came from (null = none stored).
  final String? path;

  static const empty = ModulePools({});

  bool get isEmpty => chapters.isEmpty;

  static ModulePools fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final ch = raw['chapters'];
    final out = <String, List<DuelEntry>>{};
    if (ch is Map) {
      for (final e in ch.entries) {
        final list = [
          for (final x in (e.value is List ? e.value as List : const []))
            ?DuelEntry.fromJson(x),
        ];
        if (list.isNotEmpty) out['${e.key}'] = list;
      }
    }
    return ModulePools(out, path: raw['path'] is String ? raw['path'] as String : null);
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'chapters': {
      for (final e in chapters.entries)
        e.key: [for (final x in e.value) x.toJson()],
    },
  };
}

String poolKey(int moduleId) => 'duels:$moduleId';

/// Keeps the reviewed duel pools of a module on the phone (key_values
/// `duels:<module>`, like the carousel sets): read from Cloudflare only
/// (no Supabase call), refreshed when the module's manifest path changes,
/// so the map works offline after one visit online.
class DuelPoolStore {
  DuelPoolStore({
    required AppDatabase db,
    required CdnGet get,
    required String? Function(int moduleId) manifestPath,
  }) : _db = db, // ignore: prefer_initializing_formals
       _get = get, // ignore: prefer_initializing_formals
       _path = manifestPath;

  final AppDatabase _db;
  final CdnGet _get;
  final String? Function(int moduleId) _path;

  /// The phone knows where this module's published files are (app_open
  /// "cdn"). false = not published on Cloudflare for this student yet.
  bool hasPath(int moduleId) => _path(moduleId) != null;

  Future<ModulePools> cached(int moduleId) async {
    final row = await (_db.select(
      _db.keyValues,
    )..where((t) => t.name.equals(poolKey(moduleId)))).getSingleOrNull();
    if (row == null) return ModulePools.empty;
    try {
      return ModulePools.fromJson(await decodeJsonText(row.value));
    } on FormatException {
      return ModulePools.empty;
    }
  }

  Future<Object?> _json(String path, {String? sha}) async {
    final bytes = await _get(Uri.parse('$cdnBaseUrl$path'));
    try {
      return await decodeJsonBytes(bytes, sha: sha); // big pools: off the UI thread
    } on JsonHashMismatch {
      throw StateError('hash mismatch $path');
    }
  }

  /// Downloads the pools when the manifest changed. true = new pools
  /// stored. Never throws (offline = keep what is stored).
  Future<bool> refresh(int moduleId) async {
    final path = _path(moduleId);
    if (path == null) return false;
    try {
      final old = await cached(moduleId);
      if (old.path == path && !old.isEmpty) return false;
      final manifest = await _json(path);
      if (manifest is! Map) return false;
      final duels = manifest['duels'];
      if (duels is! List || duels.isEmpty) return false;
      final chapters = <String, List<DuelEntry>>{};
      for (final d in duels) {
        if (d is! Map) continue;
        final p = d['path'];
        final sha = d['sha256'];
        if (p is! String || sha is! String) continue;
        final blob = await _json(p, sha: sha);
        final entries = blob is Map ? blob['entries'] : blob;
        if (entries is! List) continue;
        final list = [for (final e in entries) ?DuelEntry.fromJson(e)];
        if (list.isNotEmpty) chapters['${d['chapter_ref']}'] = list;
      }
      if (chapters.isEmpty) return false;
      await save(moduleId, ModulePools(chapters, path: path));
      return true;
    } catch (e) {
      appLog.info('games: pools of module $moduleId not refreshed ($e)');
      return false;
    }
  }

  Future<void> save(int moduleId, ModulePools pools) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion(
          name: Value(poolKey(moduleId)),
          value: Value(jsonEncode(pools.toJson())),
        ),
      );
}
