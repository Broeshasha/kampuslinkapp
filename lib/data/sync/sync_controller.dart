import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../content/lang_filter.dart' show withLessonLanguages;
import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/logging/logger.dart';
import '../assess/assess_providers.dart';
import '../catalog/catalog.dart';
import '../content/content_providers.dart';
import '../chat/chat_providers.dart';
import '../shop/shop_providers.dart';
import '../profile/study_level.dart';
import '../providers.dart';
import '../remote/kampus_api.dart';
import 'download_failure.dart';
import 'module_downloader.dart';
import 'module_sync.dart';
import 'server_merge.dart';
import '../learning/feed_queue_provider.dart' as feedq;
import '../learning/learning_providers.dart' as learning;
import '../local_data.dart' as local;
import '../../core/device/data_saver.dart';
import '../../core/device/device_net.dart' show readDeviceNet;
import '../../core/config/app_config.dart' show packageInfoProvider;
import '../clips/clip_providers.dart';
import '../god/app_seen.dart';

const _lastSyncKey = 'last_synced_at';
const _contentCheckKey = 'content_checked_at';
const _pausedKey = 'downloads_paused';
const _firstOkKey = 'first_download_ok';
const _assessVersionKey = 'assess_version:';
const _retryAfterKey = 'content_retry_after';
const _backoffStepKey = 'content_backoff_step';

/// B03: after a failed content pass, automatic passes wait 2, 5, 15, then
/// 60 minutes (+ up to 20 % jitter). "Retry" / pull-to-refresh skip the wait.
const contentBackoff = [
  Duration(minutes: 2),
  Duration(minutes: 5),
  Duration(minutes: 15),
  Duration(minutes: 60),
];

/// B04: automatic passes (resume, timer, network back) at most this often.
const autoPassEvery = Duration(minutes: 5);

/// B04: after a pass failed on the server: 1, 2, 5, 15 min before an
/// automatic flush, and at least 15 min before the next automatic pass.
const serverBackoff = [
  Duration(minutes: 1),
  Duration(minutes: 2),
  Duration(minutes: 5),
  Duration(minutes: 15),
];

/// B04: true when an automatic pass may run now.
bool autoPassDue({
  required DateTime now,
  DateTime? lastPass,
  int serverFailures = 0,
}) {
  if (lastPass == null) return true;
  final gap = serverFailures > 0 ? serverBackoff.last : autoPassEvery;
  return now.difference(lastPass) >= gap;
}

/// B04: true when an automatic outbox flush may run now.
bool autoFlushDue({
  required DateTime now,
  DateTime? lastPass,
  int serverFailures = 0,
}) {
  if (lastPass == null || serverFailures == 0) return true;
  final wait =
      serverBackoff[(serverFailures - 1).clamp(0, serverBackoff.length - 1)];
  return now.difference(lastPass) >= wait;
}

/// B03: a pass older than this is considered dead (the flag is cleared).
const syncWatchdog = Duration(minutes: 10);

/// Next wait for backoff [step] (0-based), with jitter in [0, 20 %).
Duration contentBackoffFor(int step, {double jitter = 0}) {
  final base = contentBackoff[step.clamp(0, contentBackoff.length - 1)];
  return base + base * jitter.clamp(0, 0.2);
}

/// Network / server trouble (worth backing off), not a bug or a 4xx.
bool isTransientFailure(AppFailure? f) =>
    f is OfflineFailure ||
    f is ServerFailure ||
    f is RateLimitedFailure ||
    (f is UnknownFailure && f.error is TimeoutException);

/// All the languages a lesson can have (the top-up target).
const allContentLanguages = ['ar', 'fr', 'en'];

/// The course language (BACKEND_CONTRACT B: "UI language + content
/// language"). Pilot content is written in French.
// TODO(lead): drop when the server falls back to the source language.
const contentLanguage = 'fr';

/// B14: which content languages to download. University modules: the UI
/// language + French (their source). Bac modules exist in Arabic (source)
/// + English only: Arabic always, English too when the UI is English.
List<String> contentLanguagesFor({required String ui, required bool bac}) =>
    bac ? [if (ui == 'en') 'en', 'ar'] : {ui, contentLanguage}.toList();

/// Feed brief C: at most one content update check a day (plus "Download
/// now" / pull-to-refresh / sign-in / semester or language change).
const contentCheckEvery = Duration(hours: 24);

/// Rough size of one lesson with its cards, questions and extras, used for
/// the size shown before the first download.
// TODO(lead): replace with the measured average (Profile > Downloads).
const lessonBytesEstimate = 40 * 1024;

typedef LessonCount = ({int done, int total});

class SyncState {
  const SyncState({
    this.running = false,
    this.lastSyncedAt,
    this.failure,
    this.downloading = const <int>{},
    this.progress = const <int, LessonCount>{},
    this.failures = const <int, DownloadFailure>{},
    this.paused = false,
    this.downloadedBytes = 0,
  });

  final bool running;
  final DateTime? lastSyncedAt;
  final AppFailure? failure;
  final Set<int> downloading;

  /// Lessons stored / in the manifest, per module being downloaded.
  final Map<int, LessonCount> progress;

  /// The last download failure per module (cleared by a good retry).
  final Map<int, DownloadFailure> failures;

  /// The student paused downloads (Profile > Downloads); kept on the phone.
  final bool paused;

  /// Bytes received this session (uncompressed JSON, for the report).
  final int downloadedBytes;

  SyncState copyWith({
    bool? running,
    DateTime? lastSyncedAt,
    AppFailure? failure,
    bool clearFailure = false,
    Set<int>? downloading,
    Map<int, LessonCount>? progress,
    Map<int, DownloadFailure>? failures,
    bool? paused,
    int? downloadedBytes,
  }) => SyncState(
    running: running ?? this.running,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    failure: clearFailure ? null : (failure ?? this.failure),
    downloading: downloading ?? this.downloading,
    progress: progress ?? this.progress,
    failures: failures ?? this.failures,
    paused: paused ?? this.paused,
    downloadedBytes: downloadedBytes ?? this.downloadedBytes,
  );
}

/// One sync pass: drain the outbox (+ offline chat), then - at most once a
/// day, or when something is missing on the phone, or when forced - refresh
/// the module list, download what is missing or changed (manifest diff, only
/// changed lesson revs, UI language + course language, mobile data allowed),
/// practice / exams of the modules whose version changed, and merge the
/// server's own progress rows. Only when signed in and online. One pass at
/// a time; Pause stops between two lessons and resumes where it was.
class SyncController extends Notifier<SyncState> {
  bool _stop = false;

  /// B03: when the current pass started (watchdog).
  DateTime? _runningSince;

  /// B03 (A-11): a forced pass asked while another pass was running.
  bool _pendingForce = false;
  final _rnd = math.Random();

  /// B04: when the last pass (or automatic flush) started, and how many
  /// passes in a row ended with server / network trouble.
  DateTime? _lastPassAt;
  int _serverFailures = 0;

  @override
  SyncState build() {
    final prefs = ref.read(sharedPrefsProvider);
    final saved = prefs.getString(_lastSyncKey);
    // The student switched language: download that language now.
    ref.listen<Locale?>(localeControllerProvider, (previous, next) {
      if (previous?.languageCode != next?.languageCode) {
        Future.microtask(() => syncNow(force: true));
      }
    });
    return SyncState(
      lastSyncedAt: saved == null ? null : DateTime.tryParse(saved),
      paused: prefs.getBool(_pausedKey) ?? false,
    );
  }

  /// Last time the content was checked against the server (null = never).
  DateTime? get contentCheckedAt {
    final raw = ref.read(sharedPrefsProvider).getString(_contentCheckKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// True once the student accepted the first full download.
  bool get firstDownloadAccepted =>
      ref.read(sharedPrefsProvider).getBool(_firstOkKey) ?? false;

  List<String> _firstLanguages() {
    final chosen = ref.read(localeControllerProvider)?.languageCode;
    final ui =
        chosen ??
        resolveLocale(
          WidgetsBinding.instance.platformDispatcher.locales,
          const <Locale>[],
        ).languageCode;
    return contentLanguagesFor(
      ui: ui,
      bac: ref.read(catalogValueProvider)?.me['track'] == 'bac',
    );
  }

  ModuleDownloader? _downloader() {
    final api = ref.read(kampusApiProvider);
    final source = ref.read(contentSourceProvider);
    if (api == null || source == null) return null;
    // CDN-2: Cloudflare first, Supabase second (same answers either way).
    return ModuleDownloader(
      ref.read(appDatabaseProvider),
      ref.read(bundleImporterProvider),
      fetchManifest: source.fetchManifest,
      fetchLesson: source.fetchLesson,
      fetchExtras: source.fetchExtras,
      fetchBundle: api.getModuleBundle,
      shouldStop: () => _stop,
      onBytes: (n) =>
          state = state.copyWith(downloadedBytes: state.downloadedBytes + n),
    );
  }

  void _busy(int id, bool busy) {
    final next = {...state.downloading};
    if (busy) {
      next.add(id);
    } else {
      next.remove(id);
    }
    state = state.copyWith(downloading: next);
  }

  void _progress(int id, int done, int total) {
    state = state.copyWith(
      progress: {...state.progress, id: (done: done, total: total)},
    );
  }

  /// Visible modules not complete on the phone (local check, no network).
  int? _lastSemester;

  /// The current semester. On some starts reading it hits a provider loop
  /// (CircularDependencyError): then the last known value, or the one saved
  /// on the phone, is used so the sync and the downloads never die.
  int? _semesterNow() {
    return _lastSemester = _savedSemester() ?? _lastSemester;
  }

  int? _savedSemester() {
    final prefs = ref.read(sharedPrefsProvider);
    // A semester chosen offline (not on the server yet) wins.
    final pending = prefs.getString('study_level_pending');
    if (pending != null) {
      try {
        final p = jsonDecode(pending);
        if (p is Map && p.containsKey('semester')) {
          final s = p['semester'];
          return s is num ? s.toInt() : int.tryParse('${s ?? ''}');
        }
      } on FormatException {
        // fall back to the server copy below
      }
    }
    final raw = prefs.getString('server_stats');
    if (raw == null) return null;
    try {
      final v = jsonDecode(raw);
      final s = v is Map ? v['current_semester'] : null;
      return s is num ? s.toInt() : int.tryParse('${s ?? ''}');
    } on FormatException {
      return null;
    }
  }

  Future<bool> _missingLocally(List<String> langs) async {
    final r = await guard(
      () => ref.read(moduleRepositoryProvider).needingDownload(langs: langs),
    );
    final semester = _semesterNow();
    return switch (r) {
      Ok(:final value) => value.any((m) => inSemester(m, semester)),
      Err() => false,
    };
  }

  /// Pause: stops between two lessons; nothing downloads until resumed.
  Future<void> pause() async {
    _stop = true;
    state = state.copyWith(paused: true);
    await ref.read(sharedPrefsProvider).setBool(_pausedKey, true);
  }

  /// The student's module list changed on the server (bac stream saved in
  /// onboarding): a pass running on the OLD list stops between two lessons
  /// and a forced pass fetches the new list (stale modules are removed).
  /// Phone session 8 Dec: a pass started before set_bac_profile kept
  /// downloading the old list -> 13x not_in_module.
  Future<void> modulesChanged() async {
    if (state.running) {
      _stop = true;
      _pendingForce = true;
      return;
    }
    await syncNow(force: true);
  }

  /// "Download now" / "Continue": resumes and checks everything at once.
  Future<void> downloadNow() async {
    _stop = false;
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setBool(_pausedKey, false);
    await prefs.setBool(_firstOkKey, true);
    state = state.copyWith(paused: false);
    await syncNow(force: true);
  }

  /// "Get ready for offline" (polish 7): one pass over EVERY semester's
  /// modules (the normal passes keep only the current semester).
  bool _everySemester = false;

  Future<void> downloadEverySemester() async {
    _everySemester = true;
    try {
      await downloadNow();
    } finally {
      _everySemester = false;
    }
  }

  /// Lesson bytes still missing on the phone, every semester (an estimate).
  /// Cancel of "Get ready for offline": the running pass stops between two
  /// lessons (no pause kept; the normal passes go on later).
  void stopPass() => _stop = true;

  Future<int> estimateEverySemester() async {
    final r = await guard(
      () => ref.read(moduleRepositoryProvider).needingDownload(langs: _firstLanguages()),
    );
    return switch (r) {
      Ok(:final value) => value.fold<int>(0, (sum, m) => sum + m.lessonCount) * lessonBytesEstimate,
      Err() => 0,
    };
  }

  /// Size shown before the first full download: refreshes the module list
  /// (one small call) and estimates the lessons still missing.
  Future<int> estimateFirstDownload() async {
    final api = ref.read(kampusApiProvider);
    final repo = ref.read(moduleRepositoryProvider);
    if (api != null && ref.read(isOnlineProvider)) {
      await guard(() async => repo.saveServerList(await api.getMyModules()));
    }
    final semester = _semesterNow();
    final r = await guard(() => repo.needingDownload(langs: _firstLanguages()));
    final lessons = switch (r) {
      Ok(:final value) =>
        value
            .where((m) => inSemester(m, semester))
            .fold<int>(0, (sum, m) => sum + m.lessonCount),
      Err() => 0,
    };
    return lessons * lessonBytesEstimate;
  }

  /// [force]: pull-to-refresh, "Download now", sign-in, semester or
  /// language change. Otherwise content is checked at most once a day,
  /// unless something is still missing on the phone (resume).
  /// [auto]: resume / timer / network back (B04 throttle). Pull-to-refresh,
  /// sign-in, Retry, semester and language changes are never throttled.
  Future<void> syncNow({bool force = false, bool auto = false}) async {
    if (auto && !force && !state.running) {
      try {
        if (!await _autoPassNow()) return;
      } catch (error, stack) {
        // storage full, database busy...: the next automatic pass tries again
        appLog.error(error, stack, reason: 'auto sync');
        return;
      }
      if (!ref.mounted) return;
    }
    try {
      await _syncNow(force: force);
    } catch (error, stack) {
      // Never leave the sync stuck as "running": nothing would download again.
      appLog.error(error, stack, reason: 'syncNow crashed');
      Analytics.log('sync_error', {'type': error.runtimeType.toString()});
      _runningSince = null;
      state = state.copyWith(running: false, failure: UnknownFailure(error));
    }
    // A forced pass (Retry, new semester, new language) asked during the
    // last pass runs now instead of being lost.
    if (_pendingForce && !state.running && ref.mounted) {
      _pendingForce = false;
      await syncNow(force: true);
    }
  }

  /// true = an automatic full pass is due; false = only unsent answers went.
  Future<bool> _autoPassNow() async {
    // data saver on mobile data (polish 8): automatic passes only send what
    // the phone has to send; lesson downloads wait for Wi-Fi or a tap
    if (await SavingData.now(ref.read(dataSaverProvider))) {
      await _flushOnly();
      return false;
    }
    final now = DateTime.now();
    if (autoPassDue(
      now: now,
      lastPass: _lastPassAt,
      serverFailures: _serverFailures,
    )) {
      return true;
    }
    if (autoFlushDue(
      now: now,
      lastPass: _lastPassAt,
      serverFailures: _serverFailures,
    )) {
      await _flushOnly();
    }
    return false;
  }

  /// app_open (file 46): me + wallet + catalog in one call. A server
  /// without it (or any error) falls back to the two old calls.
  Future<void> _appOpen(KampusApi api) async {
    final catalog = ref.read(catalogProvider.notifier);
    final wallet = ref.read(walletControllerProvider.notifier);
    final r = await guard(() async => api.appOpen(await catalog.localHash()));
    if (r case Ok(:final value)) {
      final w = value['wallet'];
      if (w is Map) await wallet.apply(w.cast<String, dynamic>());
      // CDN-2: which modules this student reads from Cloudflare (file 55;
      // nothing from an older server = Supabase for everything).
      final cdn = value['cdn'];
      await ref
          .read(sharedPrefsProvider)
          .setString(cdnPathsKey, jsonEncode(cdn is Map ? cdn : const {}));
      final c = value['catalog'];
      final hash = value['catalog_hash'];
      if (c is Map) {
        await catalog.apply(
          c.cast<String, dynamic>(),
          hash is String ? hash : null,
        );
      }
      final me = value['me'];
      if (me is Map) await applyMe(me.cast<String, dynamic>());
      return;
    }
    appLog.info('app_open failed, old calls: ${(r as Err).failure}');
    await wallet.refresh();
    await catalog.refresh();
  }

  /// The `me` part of app_open: saved on the phone, shown at once.
  /// Never `ref.invalidate(serverStatsProvider)` here: that provider
  /// watches this controller, so it is a provider loop
  /// (CircularDependencyError, every syncNow crashed, 8 Dec).
  @visibleForTesting
  Future<void> applyMe(Map<String, dynamic> me) async {
    await learning.storeServerStats(ref.read(sharedPrefsProvider), me);
    ref.read(learning.serverStatsStoredProvider.notifier).bump();
    _analyticsUser(me);
  }

  /// P1-ANALYTICS: allowed user properties + one streak_day per day.
  void _analyticsUser(Map<String, dynamic> me) {
    final year = me['academic_year'];
    // was always 'univ' (bac students too); 'univ' is only the 1.4.0 accounts
    // from this answer only: reading the catalog here made a provider cycle
    // (catalog -> server stats -> sync) and crashed every sync pass (6 Dec)
    final stream = '${me['bac_stream'] ?? ''}'.trim();
    final track = me['track'] ?? (stream.isNotEmpty ? 'bac' : null);
    Analytics.setUser(
      track: track == 'bac' ? 'bac' : 'univ',
      year: year is String ? year : null,
      uiLang: ref.read(localeControllerProvider)?.languageCode,
    );
    final prefs = ref.read(sharedPrefsProvider);
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final streak = me['current_streak'];
    if (prefs.getString('analytics_streak_day') != today &&
        streak is num &&
        streak > 0) {
      prefs.setString('analytics_streak_day', today);
      Analytics.log('streak_day', {'days': streak > 30 ? 30 : streak.toInt()});
    }
  }

  /// The app goes to the background: what waits goes out now, in one batch
  /// (nothing waiting = no call). Killed meanwhile = the ops stay on the
  /// phone and go again with the same ids (the server answers "duplicate").
  Future<void> flushOnPause() async {
    if (state.running ||
        !autoFlushDue(
          now: DateTime.now(),
          lastPass: _lastPassAt,
          serverFailures: _serverFailures,
        )) {
      return;
    }
    try {
      await _flushOnly();
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'flush on pause');
    }
  }

  /// B04: between two full passes only unsent answers go out (no call at
  /// all when the outbox is empty).
  Future<void> _flushOnly() async {
    final outboxSync = ref.read(outboxSyncProvider);
    if (outboxSync == null ||
        !ref.read(isSignedInProvider) ||
        !ref.read(isOnlineProvider)) {
      return;
    }
    final r = await outboxSync.flush();
    if (r.sent > 0) _lastPassAt = DateTime.now();
    if (isTransientFailure(r.failure)) {
      _lastPassAt = DateTime.now();
      _serverFailures++;
    } else if (r.sent > 0) {
      _serverFailures = 0;
    }
  }

  /// Automatic passes wait after a failed content check (see [contentBackoff]).
  DateTime? get contentRetryAfter {
    final raw = ref.read(sharedPrefsProvider).getString(_retryAfterKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> _backOff() async {
    final prefs = ref.read(sharedPrefsProvider);
    final step = prefs.getInt(_backoffStepKey) ?? 0;
    final wait = contentBackoffFor(step, jitter: _rnd.nextDouble() * 0.2);
    await prefs.setString(
      _retryAfterKey,
      DateTime.now().add(wait).toIso8601String(),
    );
    await prefs.setInt(_backoffStepKey, step + 1);
    appLog.info('content check backs off ${wait.inMinutes} min');
  }

  Future<void> _clearBackOff() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(_retryAfterKey);
    await prefs.remove(_backoffStepKey);
  }

  /// B01 (A-01): the phone's data belongs to the signed-in student. Another
  /// student's data is wiped BEFORE anything is sent with this token.
  Future<void> _claimLocalData() async {
    final uid = ref.read(authControllerProvider).userId;
    if (uid == null) return;
    final wiped = await local.claimLocalData(
      uid,
      ref.read(appDatabaseProvider),
      ref.read(sharedPrefsProvider),
    );
    if (!wiped || !ref.mounted) return;
    feedq.FeedQueueController.resetTrace();
    // Next turn of the event loop + never crash (a provider that is
    // rebuilding right now cannot be invalidated from here).
    Future<void>.microtask(() {
      if (!ref.mounted) return;
      for (final invalidate in <void Function()>[
        () => ref.read(learning.serverStatsStoredProvider.notifier).bump(),
        () => ref.invalidate(walletControllerProvider),
        () => ref.invalidate(catalogProvider),
        () => ref.invalidate(feedq.feedModuleProvider),
        () => ref.invalidate(feedq.feedQueueProvider),
      ]) {
        try {
          invalidate();
        } catch (error) {
          appLog.warn('invalidate after account switch: $error');
        }
      }
    });
  }

  Future<void> _syncNow({bool force = false}) async {
    await _claimLocalData();
    if (state.running) {
      final since = _runningSince;
      if (since != null && DateTime.now().difference(since) > syncWatchdog) {
        appLog.warn('sync watchdog: pass running since $since, cleared');
        state = state.copyWith(running: false);
      } else {
        if (force) _pendingForce = true;
        return;
      }
    }
    final api = ref.read(kampusApiProvider);
    final downloader = _downloader();
    if (api == null ||
        downloader == null ||
        !ref.read(isSignedInProvider) ||
        !ref.read(isOnlineProvider)) {
      return;
    }
    final prefs = ref.read(sharedPrefsProvider);
    _runningSince = DateTime.now();
    _lastPassAt = _runningSince;
    state = state.copyWith(running: true, clearFailure: true);
    AppFailure? firstFailure;
    final outboxSync = ref.read(outboxSyncProvider);
    if (outboxSync != null) {
      // B09: sign-in, pull-to-refresh, network back = no waiting.
      if (force) {
        await guard(() => ref.read(outboxRepositoryProvider).resetBackoff());
      }
      firstFailure = (await outboxSync.flush()).failure;
    }
    // ONE call: profile stats + wallet + catalog (only when it changed).
    await _appOpen(api);
    // Eagle Eye (SQL 184): this phone's build + today's small counters, once a
    // day (at most every 30 min when a counter changed). Never blocks the sync.
    unawaited(AppSeen.maybeSend(
      ref.read(sharedPrefsProvider),
      (name, params) => api.notifRpc(name, params),
      int.tryParse(ref.read(packageInfoProvider).value?.buildNumber ?? ''),
    ));
    // Lesson clips (switch lesson_clips): the placement file every 6 hours,
    // the per-clip totals once a day.
    unawaited(ref.read(lessonClipsProvider).refresh());
    unawaited(ref.read(clipCountsProvider).maybeSend(
      (name, params) => api.notifRpc(name, params),
      int.tryParse(ref.read(packageInfoProvider).value?.buildNumber ?? ''),
    ));
    // Chat messages typed offline go out with the sync too (MASTER_PLAN 7.8).
    await guard(() async {
      final chat = ref.read(chatRepositoryProvider);
      for (final moduleId in await chat.modulesWithPending()) {
        await chat.sendPending(moduleId);
      }
    });
    final langs = _firstLanguages();
    final last = contentCheckedAt;
    final retryAfter = contentRetryAfter;
    final backingOff =
        !force && retryAfter != null && DateTime.now().isBefore(retryAfter);
    final checkContent =
        !state.paused &&
        !backingOff &&
        (force ||
            last == null ||
            DateTime.now().difference(last) >= contentCheckEvery ||
            await _missingLocally(langs));
    if (!checkContent) {
      final now = DateTime.now();
      _runningSince = null;
      _serverFailures = isTransientFailure(firstFailure)
          ? _serverFailures + 1
          : 0;
      if (firstFailure == null) {
        await prefs.setString(_lastSyncKey, now.toIso8601String());
      }
      state = state.copyWith(
        running: false,
        lastSyncedAt: firstFailure == null ? now : null,
        failure: firstFailure,
      );
      return;
    }
    _stop = false;
    final service = ModuleSyncService(
      modules: ref.read(moduleRepositoryProvider),
      downloader: downloader,
      fetchModules: api.getMyModules,
      include: (m) => _everySemester || inSemester(m, _semesterNow()),
      shouldStop: () => _stop,
    );
    final report = await service.sync(
      langs,
      onBusy: _busy,
      onProgress: _progress,
    );
    state = state.copyWith(failures: report.failures);
    // Network / server trouble (not a full disk, not a bug): back off.
    final contentFailed =
        report.tripped ||
        report.failures.values.any((f) => f.transient) ||
        (report.failures.isEmpty && isTransientFailure(report.failure));
    firstFailure ??= report.failure;
    if (firstFailure == null) {
      final merged = await guard(() async {
        final progress = await api.fetchMyProgress();
        return ServerMerge(ref.read(appDatabaseProvider)).merge(progress);
      });
      switch (merged) {
        case Ok(:final value):
          appLog.info(value.toString());
        case Err(:final failure):
          firstFailure = failure;
      }
    }
    // Practice + mock exams of the current semester (contract file 15),
    // only for modules whose version changed (or when forced).
    if (firstFailure == null && !_stop) {
      await _syncAssess(
        api,
        langs,
        force: force,
        manifests: downloader.manifests,
      );
    }
    if (contentFailed) {
      await _backOff();
    } else if (firstFailure == null) {
      await _clearBackOff();
    }
    final now = DateTime.now();
    _runningSince = null;
    _serverFailures = isTransientFailure(firstFailure) || contentFailed
        ? _serverFailures + 1
        : 0;
    if (firstFailure == null) {
      await prefs.setString(_lastSyncKey, now.toIso8601String());
      if (!_stop) {
        await prefs.setString(_contentCheckKey, now.toIso8601String());
      }
    }
    state = state.copyWith(
      running: false,
      lastSyncedAt: firstFailure == null ? now : null,
      failure: firstFailure,
    );
  }

  Future<void> _syncAssess(
    KampusApi api,
    List<String> langs, {
    bool force = false,
    Map<String, Map<String, dynamic>> manifests = const {},
  }) async {
    final source = ref.read(contentSourceProvider);
    if (source == null) return;
    final store = ref.read(assessStoreProvider);
    final db = ref.read(appDatabaseProvider);
    final prefs = ref.read(sharedPrefsProvider);
    final semester = _semesterNow();
    final modules = [
      for (final m in await db.select(db.modules).get())
        if (inSemester(m, semester)) m,
    ];
    final langKey = (langs.toSet().toList()..sort()).join(',');
    for (final m in modules) {
      if (_stop) return;
      final key = '$_assessVersionKey${m.id}';
      final stamp = '${m.serverVersion}|$langKey';
      if (!force && prefs.getString(key) == stamp) continue;
      final r = await guard(() async {
        final manifest =
            manifests[ModuleDownloader.manifestKey(m.id, langs)] ??
            await source.fetchManifest(m.id, langs);
        final use = withLessonLanguages(
          langs,
          _lessonList(manifest['lessons']),
        );
        final complete = await store.applyManifest(
          m.id,
          manifest,
          fetchPractice: (chapter) => source.fetchPractice(m.id, chapter, use),
          fetchPaper: (id) => source.fetchPaper(id, use),
        );
        await store.mergeServerAttempts(await api.getMyExamAttempts(m.id));
        return complete;
      });
      switch (r) {
        // B08: a missing chapter / paper is retried at the next pass.
        case Ok(:final value):
          if (value) await prefs.setString(key, stamp);
        case Err(:final failure):
          appLog.info('practice/exams of module ${m.id}: $failure');
          // Server or network trouble: stop here, the next pass resumes.
          if (isTransientFailure(failure)) return;
      }
    }
  }

  /// "Retry" on one module (module page / onboarding).
  Future<void> retryModule(int moduleId) => downloadModule(moduleId);

  /// C11 (founder 6 Dec): the module page's «Download» = THIS module, now,
  /// with its progress at once, then the lessons or a clear error + Retry.
  /// Never silent: it no longer waits for (or hides behind) a whole-plan
  /// pass, and it ignores the semester filter of the automatic pass (the
  /// student asked for this module). Same sources as the pass: our CDN
  /// (files.kampus-link.com) first, our Supabase API second.
  Future<void> downloadModule(int moduleId) async {
    if (state.downloading.contains(moduleId)) return; // already on screen
    void fail(Object error, String step) {
      state = state.copyWith(
        failures: {
          ...state.failures,
          moduleId: DownloadFailure.from(error, moduleId: moduleId, step: step),
        },
      );
    }

    final failures = {...state.failures}..remove(moduleId);
    state = state.copyWith(
      failures: failures,
      progress: {...state.progress}..remove(moduleId),
    );
    if (!ref.read(isOnlineProvider)) return fail(const OfflineFailure(), 'start');
    final downloader = _downloader();
    if (downloader == null || !ref.read(isSignedInProvider)) {
      // no server yet (signed out / backend not started): say so
      return fail(const OfflineFailure(), 'not connected');
    }
    _stop = false;
    _busy(moduleId, true);
    try {
      final result = await downloader.download(
        moduleId,
        _firstLanguages(),
        onProgress: (done, total) => _progress(moduleId, done, total),
      );
      if (!ref.mounted) return;
      final failure = result.failure;
      if (failure != null) {
        state = state.copyWith(
          failures: {...state.failures, moduleId: failure},
        );
      } else {
        Analytics.log('module_download_complete');
        // the subject was saved on purpose: its clip posters too, on Wi-Fi only
        unawaited(ref.read(lessonClipsProvider).saveWithModule(
          moduleId,
          () async => (await readDeviceNet()).metered == false,
        ));
      }
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'download module $moduleId');
      if (ref.mounted) fail(error, 'start');
    } finally {
      if (ref.mounted) _busy(moduleId, false);
    }
  }

  /// The reader picked a language this lesson does not have yet.
  Future<DownloadFailure?> topUpLesson(int lessonId, String lang) async {
    final downloader = _downloader();
    if (downloader == null) {
      return DownloadFailure.from(
        const OfflineFailure(),
        moduleId: 0,
        step: 'language $lang for lesson $lessonId',
      );
    }
    return downloader.topUpLesson(lessonId, lang);
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

List<Object?> _lessonList(Object? v) => v is List ? v : const [];
