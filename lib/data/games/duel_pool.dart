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

/// Why a module has (or has not) its duel pools on the phone (kept in
/// memory for this session; the Play tab says the matching thing).
enum PoolStatus {
  /// Not looked at this session (pools from an earlier session may be
  /// stored).
  unknown,

  /// The phone does not know where the published files are (app_open
  /// "cdn" has no path for this module): not published for this student.
  noPath,

  /// The chapter files are being downloaded now.
  downloading,

  /// Every chapter file of the manifest is stored.
  ready,

  /// Some chapter files are stored, others failed (retried later).
  partial,

  /// The manifest lists no game questions (a real content gap).
  noGames,

  /// The manifest or every chapter file failed (offline, HTTP, hash).
  failed,
}

/// The duel pools of one module, by chapter ref, in the manifest's order.
class ModulePools {
  const ModulePools(this.chapters, {this.path, this.missing = const []});

  final Map<String, List<DuelEntry>> chapters;

  /// The manifest they came from (null = none stored).
  final String? path;

  /// Chapter refs of [path] whose file failed (downloaded again later).
  final List<String> missing;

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
    final missing = raw['missing'];
    return ModulePools(
      out,
      path: raw['path'] is String ? raw['path'] as String : null,
      missing: [if (missing is List) for (final m in missing) '$m'],
    );
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'chapters': {
      for (final e in chapters.entries)
        e.key: [for (final x in e.value) x.toJson()],
    },
    if (missing.isNotEmpty) 'missing': missing,
  };
}

String poolKey(int moduleId) => 'duels:$moduleId';

/// Keeps the reviewed duel pools of a module on the phone (key_values
/// `duels:<module>`, like the carousel sets): read from Cloudflare only
/// (no Supabase call), refreshed when the module's manifest path changes,
/// so the map works offline after one visit online.
///
/// 9 Dec (games audit B, C, E): chapter files come [concurrency] at a time;
/// one failed file no longer throws the others away (the good ones are
/// stored, the failed ones are tried again after [retryAfter]); one
/// download per module at a time; [status] says why a module has no pools.
class DuelPoolStore {
  DuelPoolStore({
    required AppDatabase db,
    required CdnGet get,
    required String? Function(int moduleId) manifestPath,
    this.concurrency = 3,
    this.retryAfter = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : _db = db, // ignore: prefer_initializing_formals
       _get = get, // ignore: prefer_initializing_formals
       _path = manifestPath,
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final CdnGet _get;
  final String? Function(int moduleId) _path;
  final DateTime Function() _now;

  /// Chapter files downloaded at the same time (2-4: light on slow data).
  final int concurrency;

  /// A failed download is not started again by itself before this.
  final Duration retryAfter;

  final _status = <int, PoolStatus>{};
  final _inflight = <int, Future<bool>>{};
  final _failedAt = <int, DateTime>{};
  final _noGamesPath = <int, String>{};

  /// The phone knows where this module's published files are (app_open
  /// "cdn"). false = not published on Cloudflare for this student yet.
  bool hasPath(int moduleId) => _path(moduleId) != null;

  /// Why this module has (or has not) pools, this session.
  PoolStatus status(int moduleId) {
    if (!hasPath(moduleId)) return PoolStatus.noPath;
    if (_inflight.containsKey(moduleId)) return PoolStatus.downloading;
    return _status[moduleId] ?? PoolStatus.unknown;
  }

  /// A download may start by itself now: not one that failed a moment
  /// ago, not a manifest already seen without game questions.
  bool mayRefresh(int moduleId) {
    final path = _path(moduleId);
    if (path == null) return false;
    if (_inflight.containsKey(moduleId)) return true; // joins it
    if (_noGamesPath[moduleId] == path) return false;
    final at = _failedAt[moduleId];
    return at == null || _now().difference(at) >= retryAfter;
  }

  /// «Retry» / back online: the next refresh starts at once.
  void forgetFailure(int moduleId) {
    _failedAt.remove(moduleId);
    _noGamesPath.remove(moduleId);
  }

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

  /// Downloads the pools when the manifest changed (or some chapter files
  /// are missing). true = new pools stored. Never throws (offline = keep
  /// what is stored). Two calls for one module share one download.
  Future<bool> refresh(int moduleId) {
    final running = _inflight[moduleId];
    if (running != null) return running;
    // (a block: returning the removed future would make it wait for itself)
    final job = _refresh(moduleId).whenComplete(() {
      _inflight.remove(moduleId);
    });
    _inflight[moduleId] = job;
    return job;
  }

  void _failed(int moduleId) {
    _status[moduleId] = PoolStatus.failed;
    _failedAt[moduleId] = _now();
  }

  Future<bool> _refresh(int moduleId) async {
    final path = _path(moduleId);
    if (path == null) return false;
    try {
      final old = await cached(moduleId);
      final same = old.path == path && !old.isEmpty;
      if (same && old.missing.isEmpty) {
        _status[moduleId] = PoolStatus.ready;
        return false;
      }
      final at = _failedAt[moduleId];
      if (same && at != null && _now().difference(at) < retryAfter) {
        _status[moduleId] = PoolStatus.partial;
        return false;
      }
      final manifest = await _json(path);
      final duels = manifest is Map ? manifest['duels'] : null;
      final files = [
        if (duels is List)
          for (final d in duels)
            if (d is Map && d['path'] is String && d['sha256'] is String)
              (ref: '${d['chapter_ref']}', path: d['path'] as String, sha: d['sha256'] as String),
      ];
      if (files.isEmpty) {
        _status[moduleId] = PoolStatus.noGames;
        _noGamesPath[moduleId] = path;
        return false;
      }
      // the chapters already stored from this manifest stay
      final got = <String, List<DuelEntry>>{
        if (same)
          for (final e in old.chapters.entries)
            if (!old.missing.contains(e.key)) e.key: e.value,
      };
      final queue = [
        for (final f in files)
          if (!got.containsKey(f.ref)) f,
      ];
      final failed = <String>[];
      var fresh = 0;
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final f = queue.removeAt(0);
          try {
            final blob = await _json(f.path, sha: f.sha);
            final entries = blob is Map ? blob['entries'] : blob;
            if (entries is! List) continue;
            final list = [for (final e in entries) ?DuelEntry.fromJson(e)];
            if (list.isNotEmpty) {
              got[f.ref] = list;
              fresh++;
            }
          } catch (e) {
            failed.add(f.ref);
            appLog.info('games: pool ${f.ref} of module $moduleId not stored ($e)');
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < concurrency.clamp(1, 4); i++) worker(),
      ]);
      if (failed.isEmpty) {
        _failedAt.remove(moduleId);
      } else {
        _failedAt[moduleId] = _now();
      }
      if (got.isEmpty) {
        if (failed.isEmpty) {
          // every file empty / no reviewed entry: nothing to play
          _status[moduleId] = PoolStatus.noGames;
          _noGamesPath[moduleId] = path;
        } else {
          _failed(moduleId);
        }
        return false;
      }
      _status[moduleId] = failed.isEmpty ? PoolStatus.ready : PoolStatus.partial;
      if (fresh == 0 && same) return false; // the failed ones failed again
      await save(
        moduleId,
        ModulePools(
          {
            for (final f in files)
              f.ref: ?got[f.ref],
          },
          path: path,
          missing: failed,
        ),
      );
      return true;
    } catch (e) {
      appLog.info('games: pools of module $moduleId not refreshed ($e)');
      _failed(moduleId);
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
