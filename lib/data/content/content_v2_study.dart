import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/fhemt/models.dart' show asMap, asMaps;
import '../assess/v2_assess.dart';
import '../brain/brain_config.dart' show brainEnabledProvider;
import '../brain/brain_plan_data.dart' show brainSkillsKey;
import '../bundle/bundle_importer.dart';
import '../db/app_database.dart';
import '../providers.dart';
import 'content_v2.dart';
import 'content_v2_cdn.dart';
import '../../core/logging/logger.dart';
import '../../core/connectivity/net_health.dart';

/// Content V2 inside the Study tab (testers; docs/claude/V2_IN_STUDY.md).
///
/// The V2 lessons of a module are stored with the normal [BundleImporter]
/// under the private module id `-moduleId`, so the existing reader, quiz,
/// cards and progress work by id, and no V1 query (by module id) ever sees
/// them. The module list and each chapter's rev are kept in key_values so a
/// V2 module opens offline after one online visit.

/// The Drift module id the V2 rows of [moduleId] are stored under.
int v2LocalModuleId(int moduleId) => -moduleId;

/// True for a lesson / card / question row stored by Content V2.
bool isV2LocalModule(int storedModuleId) => storedModuleId < 0;

const _listKey = 'cv2:modules';

/// What a stored chapter's meta holds: 2 = with skill_id / ref /
/// expected_time_s (Brain V1). An older stored chapter is fetched again once
/// (offline: the older copy stays in use).
const chapterMetaVersion = 2;
String _chapterKey(int module, String ref) => 'cv2:ch:$module:$ref';
String _v1Key(int module) => 'cv2:v1:$module';

/// A V2 module ready on the phone: every chapter stored.
class V2StudyModule {
  const V2StudyModule({
    required this.module,
    required this.v1Lessons,
  });

  final V2Module module;

  /// V2 lesson id -> its V1 lesson id (progress carry-over, display only).
  final Map<int, int> v1Lessons;

  int get id => module.id;
}

/// Pure (tested): the V1 lesson ids of a chapter payload's lessons.
Map<int, int> v1LessonMap(Map<String, dynamic> chapter) => {
  for (final l in asMaps(chapter['lessons']))
    if (l['id'] is int && l['v1_id'] is int) l['id'] as int: l['v1_id'] as int,
};

/// Pure (tested): a chapter payload the importer can store (lessons with an
/// id); null when the server said no or sent nothing usable.
List<Map<String, dynamic>>? usableLessons(Object? payload) {
  final p = asMap(payload);
  if (p['enabled'] != true || p['error'] != null) return null;
  final lessons = [
    for (final l in asMaps(p['lessons']))
      if (l['id'] is int) l,
  ];
  return lessons.isEmpty ? null : lessons;
}

class ContentV2Study {
  ContentV2Study(this._db, this._importer, this._call, {ContentV2Cdn? cdn}) : _cdn = cdn;

  final AppDatabase _db;
  final BundleImporter _importer;
  final ContentV2Call _call;
  final ContentV2Cdn? _cdn;

  /// Practice of the V2-only subjects, kept with their chapters.
  late final V2AssessStore assess = V2AssessStore(_db);

  /// The practice of one chapter. Kept when the chapter was downloaded; a
  /// chapter stored by an older app version is fetched once, alone, when
  /// the student opens its practice. Throws when it cannot be reached.
  Future<List<Map<String, dynamic>>> practiceChapter(V2Module m, String ref) async {
    final kept = await assess.practice(m.id, ref);
    if (kept != null) return kept;
    await assess.savePractice(m.id, _checked(m, ref, await _chapter(m, ref)));
    return await assess.practice(m.id, ref) ?? const [];
  }

  /// The module's exam papers (list rows). Downloads the exams file the
  /// first time and when it changed; the stored copy is fine offline.
  /// Call it only when the student opens the papers. Throws when there is
  /// no copy and the file cannot be reached.
  Future<List<Map<String, dynamic>>> examPapers(V2Module m) async {
    final kept = await assess.exams(m.id);
    if (kept != null && kept.rev == m.rev) return kept.papers;
    try {
      final cdn = _cdn, path = m.cdnPath;
      String? file;
      if (cdn != null && path != null) {
        try {
          file = await cdn.fileOf(m.id, m.rev, path, v2ExamsChapter);
        } catch (_) {
          // _chapter below decides (stored copy, or the server for testers)
        }
      }
      if (kept != null && file != null && kept.file == file) {
        await assess.sameExams(m.id, kept, m.rev);
        return kept.papers;
      }
      final p = _checked(m, v2ExamsChapter, await _chapter(m, v2ExamsChapter));
      return await assess.saveExams(m.id, m.rev, file, p);
    } catch (e) {
      appLog.info('v2 exams ${m.id}: $e');
      if (kept != null) return kept.papers;
      rethrow;
    }
  }

  static Map<String, dynamic> _checked(V2Module m, String ref, Object? answer) {
    final p = asMap(answer);
    if (p['enabled'] != true || p['error'] != null || p['module_id'] != m.id || p['chapter'] != ref) {
      throw FormatException('content v2: no ${m.id}/$ref');
    }
    return p;
  }

  /// One chapter: the CDN when the module is published there, else the
  /// server. A CDN failure falls back to the server for testers only.
  Future<Object?> _chapter(V2Module m, String ref) async {
    final cdn = _cdn, path = m.cdnPath;
    if (cdn == null || path == null) return _call(m.id, ref);
    try {
      return await cdn.chapter(m.id, m.rev, path, ref);
    } catch (e) {
      appLog.info('content v2 cdn ${m.id}/$ref: $e');
      if (!m.tester) rethrow;
      return _call(m.id, ref);
    }
  }

  Future<String?> _get(String key) async => (await (_db.select(
    _db.keyValues,
  )..where((t) => t.name.equals(key))).getSingleOrNull())?.value;

  Future<void> _put(String key, String value) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion(name: Value(key), value: Value(value)),
      );

  /// The last module list this account got (null = never asked).
  Future<List<V2Module>?> cachedModules() async {
    final raw = await _get(_listKey);
    if (raw == null) return null;
    try {
      return parseV2Modules(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Asks the server; keeps the answer; a module that is no longer V2 for
  /// this account loses its stored V2 rows. Throws when the call fails.
  Future<List<V2Module>> refreshModules() async {
    final answer = await _call(null, null);
    final m = asMap(answer);
    if (m['enabled'] != true && m['enabled'] != false) {
      throw const FormatException('content v2: no answer');
    }
    final fresh = parseV2Modules(m);
    final before = await cachedModules() ?? const <V2Module>[];
    final keep = {for (final x in fresh) x.id};
    for (final old in before) {
      if (!keep.contains(old.id)) await forget(old.id);
    }
    // only what the list needs (not the counts)
    await _put(
      _listKey,
      jsonEncode({
        'enabled': m['enabled'] == true,
        if (m['tester'] == true) 'tester': true,
        'modules': {
          for (final x in fresh)
            '${x.id}': {
              'rev': x.rev,
              'exams': x.hasExams,
              'cdn_path': ?x.cdnPath,
              'chapters': [
                for (final c in x.chapters)
                  {
                    'ref': c.ref,
                    'number': c.number,
                    'lessons': c.lessons,
                    'title': ?c.title,
                  },
              ],
            },
        },
      }),
    );
    return fresh;
  }

  /// The module's V2 lessons on the phone, every chapter at [m.rev] when the
  /// server can be reached (an older stored rev is fine offline). Null when
  /// a chapter is missing and cannot be fetched (the page then shows V1).
  ///
  /// [wantSkills] (Brain V1 stage 2, only while the brain is on): a chapter
  /// stored before its skill list was kept is fetched once more.
  Future<V2StudyModule?> prepare(V2Module m, {bool wantSkills = false}) async {
    if (m.chapters.isEmpty) return null;
    final v1 = _decodeIntMap(await _get(_v1Key(m.id)));
    for (final c in m.chapters) {
      final stored = asMap(_tryDecode(await _get(_chapterKey(m.id, c.ref))));
      // mv 2 (Brain V1): rows stored before kept no skill_id: fetched once more
      if (stored['rev'] == m.rev &&
          stored['mv'] == chapterMetaVersion &&
          (!wantSkills || await _get(brainSkillsKey(m.id, c.ref)) != null)) {
        continue;
      }
      List<Map<String, dynamic>>? lessons;
      try {
        final answer = await _chapter(m, c.ref);
        lessons = usableLessons(answer);
        // Brain V1 stage 2: the chapter's skills (prerequisites, short
        // titles) for the picker and the skill map; a small JSON
        final skills = asMap(answer)['skills'];
        if (lessons != null && skills is List) {
          await _put(brainSkillsKey(m.id, c.ref), jsonEncode(skills));
        }
        if (lessons != null && v2AssessModules.contains(m.id)) {
          try {
            await assess.savePractice(m.id, {...asMap(answer), 'chapter': c.ref});
          } catch (e) {
            // the lessons still show; the practice is asked again when opened
            appLog.warn('v2 practice ${m.id}/${c.ref}: $e');
          }
        }
      } catch (_) {
        lessons = null;
      }
      if (lessons == null) {
        if (stored.isEmpty) return null; // never stored: V1
        continue; // older copy: fine for now
      }
      final ids = [for (final l in lessons) l['id'] as int];
      final old = [
        for (final x in (stored['lessons'] is List ? stored['lessons'] as List : const []))
          if (x is int && !ids.contains(x)) x,
      ];
      await _importer.deleteLessons(old);
      for (final o in old) {
        v1.remove(o);
      }
      for (final l in lessons) {
        await _importer.importLesson(v2LocalModuleId(m.id), l);
      }
      v1.addAll(v1LessonMap({'lessons': lessons}));
      await _put(_v1Key(m.id), jsonEncode({for (final e in v1.entries) '${e.key}': e.value}));
      await _put(
        _chapterKey(m.id, c.ref),
        jsonEncode({'rev': m.rev, 'mv': chapterMetaVersion, 'lessons': ids}),
      );
    }
    return V2StudyModule(module: m, v1Lessons: v1);
  }

  /// V2 lesson id -> V1 lesson id for one module (stored map).
  Future<Map<int, int>> v1Map(int moduleId) async =>
      _decodeIntMap(await _get(_v1Key(moduleId)));

  /// Every stored V2 row and mark of [moduleId] goes.
  Future<void> forget(int moduleId) async {
    final local = v2LocalModuleId(moduleId);
    final ids = await (_db.selectOnly(_db.lessons)
          ..addColumns([_db.lessons.id])
          ..where(_db.lessons.moduleId.equals(local)))
        .map((r) => r.read(_db.lessons.id)!)
        .get();
    await _importer.deleteLessons(ids);
    await assess.forget(moduleId);
    await (_db.delete(_db.keyValues)..where(
          (t) =>
              t.name.like('cv2:ch:$moduleId:%') |
              t.name.like('cv2:sk:$moduleId:%') |
              t.name.equals(_v1Key(moduleId)),
        ))
        .go();
  }

  static Object? _tryDecode(String? raw) {
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  static Map<int, int> _decodeIntMap(String? raw) {
    final out = <int, int>{};
    for (final e in asMap(_tryDecode(raw)).entries) {
      final k = int.tryParse(e.key);
      final v = e.value;
      if (k != null && v is int) out[k] = v;
    }
    return out;
  }
}

/// Null = V2 not possible here (normal release build, no server).
final contentV2StudyProvider = Provider<ContentV2Study?>((ref) {
  final call = ref.watch(contentV2CallProvider);
  if (call == null) return null;
  return ContentV2Study(
    ref.watch(appDatabaseProvider),
    ref.watch(bundleImporterProvider),
    call,
    cdn: ref.watch(contentV2CdnProvider),
  );
});

/// What the phone knew last time (no network): lets the page wait for V2
/// only when this module was V2 before (no V1 flash for testers, no spinner
/// for everybody else).
final contentV2CachedListProvider = FutureProvider<List<V2Module>>((ref) async {
  final s = ref.watch(contentV2StudyProvider);
  if (s == null) return const [];
  try {
    return await s.cachedModules() ?? const [];
  } catch (_) {
    return const [];
  }
});

/// The V2 module list, asked once per app session (fresh, else the cache).
final contentV2StudyListProvider = FutureProvider<List<V2Module>>((ref) async {
  final s = ref.watch(contentV2StudyProvider);
  if (s == null) return const [];
  try {
    // no data: the cached list at once
    NetHealth.instance.skipIfNoData();
    return await s.refreshModules().timeout(const Duration(seconds: 12));
  } catch (_) {
    try {
      return await s.cachedModules() ?? const [];
    } catch (_) {
      return const [];
    }
  }
});

/// The V2 module to show in Study, or null = show V1 (never an error).
final contentV2StudyModuleProvider =
    FutureProvider.family<V2StudyModule?, int>((ref, moduleId) async {
      final s = ref.watch(contentV2StudyProvider);
      if (s == null) return null;
      try {
        final list = await ref.watch(contentV2StudyListProvider.future);
        V2Module? m;
        for (final x in list) {
          if (x.id == moduleId) m = x;
        }
        if (m == null) return null;
        return await s.prepare(m, wantSkills: ref.watch(brainEnabledProvider));
      } catch (_) {
        return null;
      }
    });

/// A V2 lesson whose V1 lesson is done counts as done (display only;
/// docs/claude/V2_IN_STUDY.md). False for V1 lessons and normal builds.
final v2CarriedDoneProvider = StreamProvider.family<bool, (int, int)>((
  ref,
  key,
) async* {
  final (moduleId, lessonId) = key;
  final s = ref.watch(contentV2StudyProvider);
  if (s == null) {
    yield false;
    return;
  }
  final v1 = (await s.v1Map(moduleId))[lessonId];
  if (v1 == null) {
    yield false;
    return;
  }
  final db = ref.watch(appDatabaseProvider);
  yield* (db.select(db.lessonProgress)..where((t) => t.lessonId.equals(v1)))
      .watchSingleOrNull()
      .map((r) => r?.completed ?? false);
});

/// The V1 lessons among [v1Ids] that are done (module page ticks).
final v1DoneAmongProvider = StreamProvider.family<Set<int>, String>((
  ref,
  idsKey,
) {
  final ids = [
    for (final s in idsKey.split(',')) ?int.tryParse(s),
  ];
  if (ids.isEmpty) return Stream.value(const <int>{});
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.lessonProgress)
        ..where((t) => t.lessonId.isIn(ids) & t.completed.equals(true)))
      .watch()
      .map((rows) => {for (final r in rows) r.lessonId});
});
