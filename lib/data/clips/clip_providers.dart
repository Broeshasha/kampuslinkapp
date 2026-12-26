import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/config/phase2_flags.dart';
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/connectivity/net_health.dart';
import '../../core/device/device_net.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import '../db/app_database.dart';
import '../lessons/lesson_content.dart';
import '../providers.dart' show appDatabaseProvider;
import 'clip_counts.dart';
import 'clip_files.dart';
import 'lesson_clips.dart';

/// app_config `lesson_clips` (missing = off). Off = no request at all.
final lessonClipsOnProvider = Provider<bool>(
  (ref) => ref.watch(phase2FlagsProvider.select((f) => f.lessonClips)),
);

/// Reads the placement file's text; null = could not. Tests replace it.
final clipPlacementsFetchProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final r = await NetHealth.instance.guard(() {
      NetHealth.instance.skipIfNoData();
      return http.get(Uri.parse('$cdnBaseUrl$clipPlacementsPath')).timeout(const Duration(seconds: 15));
    });
    return r.statusCode == 200 ? utf8.decode(r.bodyBytes, allowMalformed: true) : null;
  },
);

final clipFilesProvider = Provider<ClipFiles>((ref) => ClipFiles());

final clipCountsProvider = Provider<ClipCounts>((ref) => ClipCounts(ref.watch(sharedPrefsProvider)));

/// May a clip start by itself on this network? Only when we KNOW it is
/// Wi-Fi and Android's Data Saver is off. Tests replace it.
final clipAutoDataProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final n = await readDeviceNet();
    return n.metered == false && n.dataSaver != true;
  },
);

final lessonClipsProvider = Provider<LessonClips>(
  (ref) => LessonClips(
    db: ref.watch(appDatabaseProvider),
    prefs: ref.watch(sharedPrefsProvider),
    files: ref.watch(clipFilesProvider),
    fetch: ref.watch(clipPlacementsFetchProvider),
    on: () => ref.read(lessonClipsOnProvider),
    online: () => ref.read(isOnlineProvider),
    build: () async => int.tryParse((await ref.read(packageInfoProvider.future))?.buildNumber ?? ''),
  ),
);

(String?, int?) _unitOf(String? json) {
  try {
    final u = jsonDecode(json ?? '{}');
    if (u is! Map) return (null, null);
    final ref = u['ref'], n = u['number'];
    return (ref is String ? ref : null, n is num ? n.toInt() : null);
  } on FormatException {
    return (null, null);
  }
}

/// block id -> the clips that come after it, for one open lesson.
Map<String, List<ClipPlace>> clipsOfLesson(ClipPlacements p, LessonContent lesson) {
  if (p.places.isEmpty) return const {};
  final (ref, number) = _unitOf(lesson.row.unitJson);
  return p.forLesson(
    storedModule: lesson.row.moduleId,
    chapterRef: ref,
    chapterNumber: number,
    blockIds: [for (final b in lesson.blocks) '${b['id']}'],
  );
}

/// The placement file on the phone + the posters saved with the lessons.
class LessonClips {
  LessonClips({
    required this.db,
    required this.prefs,
    required this.files,
    required this.fetch,
    required this.on,
    required this.online,
    required this.build,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AppDatabase db;
  final SharedPreferences prefs;
  final ClipFiles files;
  final Future<String?> Function() fetch;
  final bool Function() on;
  final bool Function() online;
  final Future<int?> Function() build;
  final DateTime Function() _now;

  static const _bodyKey = 'clips:placements';
  static const _okKey = 'clips_ok_at';
  static const _tryKey = 'clips_try_at';
  static const refreshEvery = Duration(hours: 6);
  static const retryAfter = Duration(minutes: 30);

  /// Nothing on the phone yet: every lesson opening may ask, once a minute.
  static const retryMissing = Duration(minutes: 1);

  ClipPlacements? _memory;
  Future<bool>? _refreshing;

  /// What the phone has now (no network). Off = nothing.
  Future<ClipPlacements> saved() async {
    if (!on()) return ClipPlacements.none;
    final m = _memory;
    if (m != null) return m;
    try {
      final row = await (db.select(db.keyValues)..where((t) => t.name.equals(_bodyKey))).getSingleOrNull();
      return _memory ??= ClipPlacements.parse(row?.value, build: await build());
    } catch (e) {
      appLog.info('clips: ${e.runtimeType}');
      return ClipPlacements.none;
    }
  }

  bool get _due {
    final now = _now().millisecondsSinceEpoch;
    bool within(String key, Duration d) {
      final at = prefs.getInt(key);
      return at != null && now >= at && now - at < d.inMilliseconds;
    }

    if (_memory?.places.isEmpty ?? false) return !within(_tryKey, retryMissing);
    return !within(_okKey, refreshEvery) && !within(_tryKey, retryAfter);
  }

  /// Reads the file again when it is 6 hours old. true = it changed.
  Future<bool> refresh({bool force = false}) {
    if (!on() || !online() || (!force && !_due)) return Future.value(false);
    return _refreshing ??= _refresh().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<bool> _refresh() async {
    try {
      final now = _now().millisecondsSinceEpoch;
      await prefs.setInt(_tryKey, now);
      final body = await fetch();
      if (body == null) return false;
      // a broken file never replaces a good one
      final j = jsonDecode(body);
      if (j is! Map || j['clips'] is! Map || j['places'] is! List) return false;
      await prefs.setInt(_okKey, now);
      final row = await (db.select(db.keyValues)..where((t) => t.name.equals(_bodyKey))).getSingleOrNull();
      if (row?.value == body) return false;
      await db
          .into(db.keyValues)
          .insertOnConflictUpdate(KeyValuesCompanion(name: const Value(_bodyKey), value: Value(body)));
      final fresh = _memory = ClipPlacements.parse(body, build: await build());
      if (fresh.places.isNotEmpty) unawaited(files.cleanOld(fresh.clips));
      return true;
    } catch (e) {
      appLog.info('clips: placements not refreshed (${e.runtimeType})');
      return false;
    }
  }

  /// The clips of the lessons stored on this phone (one module, or all).
  Future<List<LessonClip>> ofStoredLessons({int? module}) async {
    final p = await saved();
    if (p.places.isEmpty) return const [];
    final q = db.selectOnly(db.lessons, distinct: true)..addColumns([db.lessons.moduleId, db.lessons.unitJson]);
    final have = <(int, String)>{};
    for (final r in await q.get()) {
      final m = r.read(db.lessons.moduleId)!;
      if (module != null && m.abs() != module) continue;
      final (ref, n) = _unitOf(r.read(db.lessons.unitJson));
      final chapter = ref ?? (n == null ? null : 'chapter_${'$n'.padLeft(2, '0')}');
      if (chapter != null) have.add((m, chapter));
    }
    return {
      for (final x in p.places)
        if ((x.v1 && have.contains((x.module, x.chapter))) || (x.v2 && have.contains((-x.module, x.chapter))))
          x.clip.id: x.clip,
    }.values.toList();
  }

  /// "Get ready for offline": the posters of every stored lesson
  /// (a clip is kept on the phone only after it was watched).
  Future<int> offlineBytes() async {
    if (!on()) return 0;
    await refresh();
    return files.missingPosterBytes(await ofStoredLessons());
  }

  Future<void> saveOffline({bool Function()? stop, int? module}) async {
    if (!on()) return;
    await refresh();
    final clips = await ofStoredLessons(module: module);
    if (clips.isEmpty) return;
    if (!await files.savePosters(clips, stop: stop)) {
      throw StateError('some clip posters were not saved');
    }
  }

  /// After the student downloaded one subject: its clip posters too, on Wi-Fi only.
  Future<void> saveWithModule(int module, Future<bool> Function() wifi) async {
    try {
      if (!on() || !await wifi()) return;
      await saveOffline(module: module);
    } catch (e) {
      appLog.info('clips of module $module: ${e.runtimeType}');
    }
  }
}
