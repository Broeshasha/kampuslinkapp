import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/foundation.dart' show ValueNotifier, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/box_migration.dart' show brainDayOf;
import '../../brain/skill_levels.dart' show SkillLevel;
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../brain/brain_config.dart' show brainEnabledProvider;
import '../brain/brain_plan_data.dart' show readPlanState;
import '../brain/brain_plan_service.dart' show brainPlanServiceProvider;
import '../brain/brain_providers.dart' show brainProvider;
import '../content/content_source.dart' show cdnBaseUrl;
import '../db/app_database.dart';
import '../lessons/lesson_content.dart' show lessonHeadline;
import '../profile/study_level.dart' show visibleModuleIdsProvider;
import '../providers.dart' show appDatabaseProvider;
import 'video_cache.dart';
import 'video_history.dart';
import 'video_models.dart';
import 'video_policy.dart';
import 'video_recommender.dart';

// ---------------------------------------------------------------- paths

/// The emergency brake (founder 19 Dec, FINAL): `{"videos":"on"}` or "off".
/// Always this path (also in test builds).
const videoSwitchPath = 'v2/video/config.json';

/// Where the catalogs live. Test builds: `--dart-define=FHEMT_VIDEO_PATH=v2/video/_test/TEST1`
/// (the 9 test videos) until the real catalog is published.
const videoBasePath = String.fromEnvironment('FHEMT_VIDEO_PATH', defaultValue: 'v2/video');

String videoCatalogPath(int moduleId) => '$videoBasePath/$moduleId.json';

/// The switch and the catalogs are read at most this often.
const videoCheckEvery = Duration(hours: 6);

/// After a failed read, wait this long before trying again (the last value stays).
const videoRetryAfter = Duration(minutes: 30);

typedef VideoFetch = Future<({int status, String body})> Function(String path);

Future<({int status, String body})> defaultVideoFetch(String path) async {
  final r = await http.get(Uri.parse('$cdnBaseUrl$path')).timeout(const Duration(seconds: 15));
  return (status: r.statusCode, body: utf8.decode(r.bodyBytes, allowMalformed: true));
}

final videoFetchProvider = Provider<VideoFetch>((ref) => defaultVideoFetch);
final videoClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

// ---------------------------------------------------------------- the switch

const _switchKey = 'video_switch';
const _switchAtKey = 'video_switch_at';
const _switchTryKey = 'video_switch_try';

/// "on" / "off" from config.json; null = unreadable (keep the last value).
bool? parseVideoSwitch(String body) {
  try {
    final j = jsonDecode(body);
    if (j is! Map) return null;
    final v = '${j['videos'] ?? ''}'.trim().toLowerCase();
    return v == 'on' ? true : (v == 'off' ? false : null);
  } on FormatException {
    return null;
  }
}

/// Is it time to read the switch / a catalog again?
bool videoCheckDue({required int? lastOkMs, required int? lastTryMs, required int nowMs}) {
  if (lastTryMs != null && nowMs - lastTryMs < videoRetryAfter.inMilliseconds && nowMs >= lastTryMs) return false;
  return lastOkMs == null || nowMs - lastOkMs >= videoCheckEvery.inMilliseconds || nowMs < lastOkMs;
}

/// The emergency brake: true = videos may show. Never read = on; a failed
/// read keeps the last value; read at most every 6 hours.
class VideoSwitch extends Notifier<bool> {
  Timer? _timer;

  /// Done when the first read of the switch (this app run) has finished. The
  /// catalogs wait for it, so "off" means NO catalog reads (founder 20 Dec).
  Future<void> get firstCheck => _first.future;
  final _first = Completer<void>();

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  bool build() {
    ref.onDispose(() => _timer?.cancel());
    final on = _prefs.getString(_switchKey) != 'off';
    Future.microtask(check);
    return on;
  }

  Future<void> check() async {
    _timer?.cancel();
    final now = ref.read(videoClockProvider)().millisecondsSinceEpoch;
    final due = videoCheckDue(
      lastOkMs: _prefs.getInt(_switchAtKey),
      lastTryMs: _prefs.getInt(_switchTryKey),
      nowMs: now,
    );
    if (due) {
      await _prefs.setInt(_switchTryKey, now);
      try {
        final r = await ref.read(videoFetchProvider)(videoSwitchPath);
        final v = r.status == 200 ? parseVideoSwitch(r.body) : null;
        if (v != null) {
          await _prefs.setString(_switchKey, v ? 'on' : 'off');
          await _prefs.setInt(_switchAtKey, now);
          await _prefs.remove(_switchTryKey);
          if (ref.mounted && state != v) state = v;
        }
      } catch (e) {
        appLog.warn('video switch: $e');
      }
    }
    if (!_first.isCompleted) _first.complete();
    // while the app stays open: check again later
    if (ref.mounted) _timer = Timer(videoRetryAfter, check);
  }
}

final videoSwitchProvider = NotifierProvider<VideoSwitch, bool>(VideoSwitch.new);

// ---------------------------------------------------------------- catalogs

String _catKey(int m) => 'video_cat:$m';
String _catAtKey(int m) => 'video_cat_at:$m';
String _catTryKey(int m) => 'video_cat_try:$m';

/// The student's videos (their stream's modules). Empty = no video UI at all
/// (switch off, no catalog, nothing for this stream).
class VideoLibraryController extends AsyncNotifier<VideoLibrary> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  Future<VideoLibrary> build() async {
    if (!ref.watch(videoSwitchProvider)) return VideoLibrary.empty;
    final modules = ref.watch(visibleModuleIdsProvider);
    if (modules.isEmpty) return VideoLibrary.empty;
    final lib = _cached(modules);
    Future.microtask(() async {
      // read the switch first: "off" (or off now) = no catalog reads at all
      await ref.read(videoSwitchProvider.notifier).firstCheck;
      if (ref.mounted && ref.read(videoSwitchProvider)) await refresh(modules);
    });
    return lib;
  }

  VideoLibrary _cached(Iterable<int> modules) => VideoLibrary({
    for (final m in modules)
      if (_prefs.getString(_catKey(m)) case final String body when body.isNotEmpty)
        if (VideoCatalog.parse(m, body).videos case final v when v.isNotEmpty) m: v,
  });

  /// Reads the stale catalogs (at most every 6 hours each). 404 = none.
  Future<void> refresh(Set<int> modules, {bool force = false}) async {
    final fetch = ref.read(videoFetchProvider);
    final now = ref.read(videoClockProvider)().millisecondsSinceEpoch;
    var changed = false;
    for (final m in modules) {
      if (!force &&
          !videoCheckDue(lastOkMs: _prefs.getInt(_catAtKey(m)), lastTryMs: _prefs.getInt(_catTryKey(m)), nowMs: now)) {
        continue;
      }
      await _prefs.setInt(_catTryKey(m), now);
      try {
        final r = await fetch(videoCatalogPath(m));
        final String? body = switch (r.status) {
          200 => r.body,
          404 || 403 => '', // no catalog for this module
          _ => null,
        };
        if (body == null) continue;
        if ((_prefs.getString(_catKey(m)) ?? '') != body) changed = true;
        await _prefs.setString(_catKey(m), body);
        await _prefs.setInt(_catAtKey(m), now);
        await _prefs.remove(_catTryKey(m));
      } catch (e) {
        appLog.warn('video catalog $m: $e');
      }
    }
    if (changed && ref.mounted && ref.read(videoSwitchProvider)) {
      state = AsyncData(_cached(modules));
    }
  }
}

final videoLibraryProvider = AsyncNotifierProvider<VideoLibraryController, VideoLibrary>(
  VideoLibraryController.new,
);

/// The library now (empty while loading / switch off): what screens check
/// before showing any video UI.
final videoLibraryNowProvider = Provider<VideoLibrary>((ref) {
  if (!ref.watch(videoSwitchProvider)) return VideoLibrary.empty;
  return ref.watch(videoLibraryProvider).value ?? VideoLibrary.empty;
});

// ---------------------------------------------------------------- phone state

const _device = MethodChannel('fhemt/device');

/// Free storage (bytes) seen last; null = unknown. Feeds the cache budget.
int? videoFreeBytes;

/// Wi-Fi or not, data saver, free storage (MainActivity.kt 'network'), plus
/// the RAM class. Never throws; unknown = the careful side.
Future<VideoNetState> readVideoNet({required bool online, required bool lowRam}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return VideoNetState(online: online, metered: false, dataSaver: false, lowRam: lowRam);
  }
  try {
    final m = await _device.invokeMapMethod<Object?, Object?>('network').timeout(const Duration(seconds: 3));
    final free = m?['freeBytes'];
    if (free is num) videoFreeBytes = free.toInt();
    return VideoNetState(
      online: online,
      metered: m?['metered'] != false,
      dataSaver: m?['dataSaver'] == true,
      lowRam: lowRam,
    );
  } catch (e) {
    appLog.warn('video net: $e');
    return VideoNetState(online: online, metered: true, dataSaver: false, lowRam: lowRam);
  }
}

final videoCacheProvider = Provider<VideoCache>((ref) {
  final c = VideoCache(budget: () => videoCacheBudget(videoFreeBytes));
  ref.onDispose(c.close);
  return c;
});

/// Muted until the student unmutes (speaker icon or volume-up); then it stays
/// unmuted until the app closes (memory only, never saved).
final videoMuted = ValueNotifier<bool>(true);

// ---------------------------------------------------------------- history + events

const _historyKey = 'video_history_v1';

/// Where a video was opened (kl-brain source names).
abstract final class VideoSource {
  static const reels = 'reels';
  static const free = 'free'; // chapter / home / watch why
}

/// History on the phone + anonymous events into the brain pipeline
/// (kind 'video'; only when the brain is on, like every brain event).
class VideoHistoryController extends Notifier<VideoHistory> {
  @override
  VideoHistory build() => VideoHistory.decode(ref.read(sharedPrefsProvider).getString(_historyKey));

  int get _nowMs => ref.read(videoClockProvider)().millisecondsSinceEpoch;

  Future<void> _save(VideoHistory h) async {
    state = h;
    await ref.read(sharedPrefsProvider).setString(_historyKey, h.encode());
  }

  /// One brain event: item = "<action>:<video id>" (kl-brain keeps 64 chars).
  Future<void> _event(VideoItem v, String action, String source, {int? ms, bool? correct, String? extra}) async {
    if (!ref.read(brainEnabledProvider)) return;
    try {
      final now = ref.read(videoClockProvider)();
      final db = ref.read(appDatabaseProvider);
      await db.into(db.brainEvents).insert(
        BrainEventsCompanion.insert(
          kind: 'video',
          source: source,
          ref: Value(extra == null ? '$action:${v.id}' : '$action:${v.id}:$extra'),
          moduleId: Value(v.moduleId),
          skillId: Value(v.skill),
          timeMs: Value(ms?.clamp(0, 600000).toInt()),
          correct: Value(correct),
          offline: Value(!ref.read(isOnlineProvider)),
          atMs: now.toUtc().millisecondsSinceEpoch,
          tzMin: Value(now.timeZoneOffset.inMinutes),
        ),
      );
    } catch (e) {
      appLog.warn('video event: $e');
    }
  }

  Future<void> started(VideoItem v, String source) async {
    final s = state.of(v.id);
    var h = state.put(v.id, s.copyWith(
      starts: s.starts + 1,
      lastMs: _nowMs,
      mistakeShownDay: v.kind == VideoKind.mistake ? brainDayOf(ref.read(videoClockProvider)()) : null,
    )).count('starts');
    await _save(h);
    await _event(v, 'start', source);
  }

  Future<void> quartile(VideoItem v, int q, int ms, String source) async {
    await _save(state.count('q$q'));
    await _event(v, 'q$q', source, ms: ms);
  }

  Future<void> completed(VideoItem v, int ms, String source) async {
    final s = state.of(v.id);
    await _save(state.put(v.id, s.copyWith(completes: s.completes + 1, lastMs: _nowMs)).count('completes'));
    await _event(v, 'complete', source, ms: ms);
  }

  /// Left before 2 seconds: the recommender lowers it.
  Future<void> skipped(VideoItem v, int ms, String source) async {
    final s = state.of(v.id);
    await _save(state.put(v.id, s.copyWith(quickSkips: s.quickSkips + 1, lastMs: _nowMs)).count('skips'));
    await _event(v, 'skip', source, ms: ms);
  }

  Future<void> unmuted(VideoItem v, String source) async {
    await _save(state.count('unmutes'));
    await _event(v, 'unmute', source);
  }

  /// "Practice this" finished: [right] of [total] right.
  Future<void> practiced(VideoItem v, int right, int total) async {
    await _save(state.count('practice_runs').count('practice_answers', total).count('practice_right', right));
    await _event(v, 'practice_after', VideoSource.free, correct: total > 0 && right * 2 >= total, extra: '$right/$total');
  }
}

final videoHistoryProvider = NotifierProvider<VideoHistoryController, VideoHistory>(VideoHistoryController.new);

// ---------------------------------------------------------------- recommender inputs

/// What the brain knows, for the Reels order. Brain off = chapter order only.
final videoRecoContextProvider = FutureProvider.autoDispose<RecoContext>((ref) async {
  final today = brainDayOf(ref.read(videoClockProvider)());
  final brainOn = ref.watch(brainEnabledProvider);
  if (!brainOn) return RecoContext(brainOn: false, today: today);
  final db = ref.read(appDatabaseProvider);
  try {
    final st = await readPlanState(db);
    final weak = <String>{};
    for (final s in await ref.read(brainProvider).allSkills()) {
      if (s.level == SkillLevel.learning) weak.add(s.skillId);
    }
    final plan = await ref.read(brainPlanServiceProvider).cachedPlan();
    final planSkills = <String>{
      ?plan?.learnSkill,
      for (final seg in plan?.dayPlan?.segments ?? const []) for (final b in seg.blocks) ?b.skill,
      for (final b in plan?.plan.blocks ?? const []) ?b.skill,
    };
    return RecoContext(
      brainOn: true,
      today: today,
      misconceptionDays: {for (final e in st.mcHistory.entries) e.key: e.value.seen},
      weakSkills: weak,
      planSkills: planSkills,
      currentChapter: await _currentChapters(db),
    );
  } catch (e) {
    appLog.warn('video reco: $e');
    return RecoContext(brainOn: true, today: today);
  }
});

/// module -> chapter number of the lesson the student opened last (brain view events).
Future<Map<int, int>> _currentChapters(AppDatabase db) async {
  final views = await (db.select(db.brainEvents)
        ..where((t) => t.kind.equals('view'))
        ..orderBy([(t) => OrderingTerm.desc(t.atMs)])
        ..limit(200))
      .get();
  final lastLesson = <int, int>{};
  for (final e in views) {
    final m = e.moduleId, l = e.itemId;
    if (m != null && l != null) lastLesson.putIfAbsent(m, () => l);
  }
  if (lastLesson.isEmpty) return const {};
  final rows = await (db.select(db.lessons)..where((t) => t.id.isIn(lastLesson.values))).get();
  final out = <int, int>{};
  for (final r in rows) {
    final n = lessonHeadline(r, 'ar').unitNumber;
    if (n != null) out[r.moduleId.abs()] = n;
  }
  return out;
}

/// The Reels list for now.
final videoFeedProvider = FutureProvider.autoDispose<List<VideoItem>>((ref) async {
  final lib = ref.watch(videoLibraryNowProvider);
  if (lib.isEmpty) return const [];
  final ctx = await ref.watch(videoRecoContextProvider.future);
  return recommendVideos(pool: lib.all.toList(), history: ref.read(videoHistoryProvider), ctx: ctx, count: 40);
});
