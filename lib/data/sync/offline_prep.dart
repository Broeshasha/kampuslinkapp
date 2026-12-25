import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/device/device_net.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../brain/brain_plan_data.dart' show brainSubjectOf;
import '../brain/brain_plan_service.dart';
import '../clips/clip_providers.dart';
import '../content/content_v2_study.dart';
import '../core_loop/core_loop_repository.dart' show coreLoopRepositoryProvider;
import '../core_loop/daily5_progress.dart' show bacStreamProvider;
import '../games/games_providers.dart' show duelPoolStoreProvider;
import 'sync_controller.dart';

/// "Get ready for offline" (polish 7): ONE button that puts on the phone
/// everything a week without internet needs, in this order:
/// lessons (every semester, V1), V2 chapters, brain files + placement banks,
/// game pools, the Daily 5 week. Shows the size first, Wi-Fi only by
/// default, progress, resume (finished parts are not done again for 7 days),
/// cancel, then "Ready for offline ✓".
class OfflinePrepStep {
  const OfflinePrepStep(this.key, this.run, {this.estimate});

  /// lessons / v2 / clips / brain / games / daily5 (also the text key).
  final String key;
  final Future<void> Function(bool Function() cancelled) run;

  /// Bytes this part may download (null = small).
  final Future<int> Function()? estimate;
}

class OfflinePrepState {
  const OfflinePrepState({
    this.running = false,
    this.step = 0,
    this.steps = 0,
    this.current,
    this.readyAt,
    this.needWifi = false,
    this.failed = const [],
  });

  final bool running;

  /// Parts finished in this run (for the progress bar) / all parts.
  final int step, steps;

  /// The part running now (its key).
  final String? current;

  /// The last time every part finished.
  final DateTime? readyAt;

  /// Wi-Fi only is on and the phone is on mobile data: nothing started.
  final bool needWifi;

  /// Parts that could not finish (kept for the next tap).
  final List<String> failed;

  double get progress => steps == 0 ? 0 : step / steps;
}

const offlinePrepDoneKey = 'offline_prep:done';
const offlinePrepAtKey = 'offline_prep:at';
const offlinePrepReadyKey = 'offline_prep:ready_at';

/// A finished part is not done again for this long (resume).
const offlinePrepFresh = Duration(days: 7);

/// The parts, in order. Tests replace it.
final offlinePrepStepsProvider = Provider<List<OfflinePrepStep>>((ref) {
  final sync = ref.read(syncControllerProvider.notifier);
  return [
    OfflinePrepStep(
      'lessons',
      (cancelled) async {
        final stop = Timer.periodic(const Duration(milliseconds: 300), (_) {
          if (cancelled()) sync.stopPass();
        });
        try {
          await sync.downloadEverySemester();
        } finally {
          stop.cancel();
        }
      },
      estimate: sync.estimateEverySemester,
    ),
    OfflinePrepStep('v2', (cancelled) async {
      final v2 = ref.read(contentV2StudyProvider);
      if (v2 == null) return;
      final list = await v2.refreshModules();
      for (final m in list) {
        if (cancelled()) return;
        await v2.prepare(m);
      }
    }, estimate: () async => 0),
    // after the lessons: the clip posters (not the clips) of what is now on the phone
    if (ref.watch(lessonClipsOnProvider))
      OfflinePrepStep(
        'clips',
        (cancelled) => ref.read(lessonClipsProvider).saveOffline(stop: cancelled),
        estimate: () => ref.read(lessonClipsProvider).offlineBytes(),
      ),
    OfflinePrepStep('brain', (cancelled) async {
      final svc = ref.read(brainPlanServiceProvider);
      final done = <String>{};
      for (final id in await svc.storedModules()) {
        if (cancelled()) return;
        final subject = brainSubjectOf(id);
        if (subject == null || !done.add(subject)) continue;
        await svc.cdn.ladder(subject);
        await svc.cdn.bacPoints(subject);
        await svc.cdn.misconceptions(subject);
        await svc.cdn.placementBank(subject);
      }
    }),
    OfflinePrepStep('games', (cancelled) async {
      final pools = ref.read(duelPoolStoreProvider);
      final svc = ref.read(brainPlanServiceProvider);
      for (final id in await svc.storedModules()) {
        if (cancelled()) return;
        await pools.refresh(id);
      }
    }),
    OfflinePrepStep('daily5', (cancelled) async {
      final stream = ref.read(bacStreamProvider);
      if (stream == null) return;
      await ref.read(coreLoopRepositoryProvider).prefetchDaily5Ahead(stream);
    }),
  ];
});

/// Is the phone on mobile data? Tests replace it.
final offlinePrepMeteredProvider = Provider<Future<bool> Function()>(
  (ref) => () async => (await readDeviceNet()).metered ?? false,
);

class OfflinePrepController extends Notifier<OfflinePrepState> {
  bool _cancel = false;

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  OfflinePrepState build() => OfflinePrepState(
    readyAt: DateTime.tryParse(_prefs.getString(offlinePrepReadyKey) ?? ''),
  );

  /// Parts finished in the last 7 days (resume).
  Set<String> get _done {
    final at = DateTime.tryParse(_prefs.getString(offlinePrepAtKey) ?? '');
    if (at == null || DateTime.now().difference(at) > offlinePrepFresh) return {};
    return {...?_prefs.getStringList(offlinePrepDoneKey)};
  }

  Future<void> _markDone(String key) async {
    final done = {..._done, key};
    await _prefs.setStringList(offlinePrepDoneKey, done.toList());
    await _prefs.setString(offlinePrepAtKey, DateTime.now().toIso8601String());
  }

  /// The size to show before starting (parts already done are not counted).
  Future<int> estimate() async {
    final done = _done;
    var bytes = 0;
    for (final s in ref.read(offlinePrepStepsProvider)) {
      if (done.contains(s.key)) continue;
      try {
        bytes += await (s.estimate?.call() ?? Future.value(_smallPart));
      } catch (_) {}
    }
    return bytes;
  }

  /// Brain files, pools, a Daily 5 week: a few hundred KB each.
  static const _smallPart = 400 * 1024;

  Future<void> start({bool wifiOnly = true}) async {
    if (state.running) return;
    if (wifiOnly && await ref.read(offlinePrepMeteredProvider)()) {
      state = OfflinePrepState(readyAt: state.readyAt, needWifi: true);
      return;
    }
    _cancel = false;
    final steps = ref.read(offlinePrepStepsProvider);
    final done = _done;
    final failed = <String>[];
    var i = 0;
    state = OfflinePrepState(running: true, steps: steps.length, readyAt: state.readyAt);
    for (final s in steps) {
      if (_cancel) break;
      if (!done.contains(s.key)) {
        state = OfflinePrepState(
          running: true, step: i, steps: steps.length, current: s.key, readyAt: state.readyAt,
        );
        try {
          await s.run(() => _cancel);
          if (!_cancel) await _markDone(s.key);
        } catch (e) {
          appLog.warn('offline prep ${s.key}: $e');
          failed.add(s.key);
        }
      }
      i++;
    }
    DateTime? ready = state.readyAt;
    if (!_cancel && failed.isEmpty) {
      ready = DateTime.now();
      await _prefs.setString(offlinePrepReadyKey, ready.toIso8601String());
      // the next tap checks everything again
      await _prefs.remove(offlinePrepDoneKey);
    }
    state = OfflinePrepState(
      steps: steps.length, step: _cancel ? i : steps.length, readyAt: ready, failed: failed,
    );
  }

  void cancel() => _cancel = true;
}

final offlinePrepProvider = NotifierProvider<OfflinePrepController, OfflinePrepState>(
  OfflinePrepController.new,
);
