import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../catalog/catalog.dart' show catalogValueProvider;
import '../providers.dart' show appDatabaseProvider;
import 'brain_backup.dart';
import 'brain_config.dart';
import 'brain_home.dart' show brainHomeSwitchProvider;
import 'brain_service.dart';
import 'brain_uploader.dart';
import '../../core/device/device_net.dart';

/// The brain of this phone. Its methods do nothing while the switch is off.
final brainProvider = Provider<Brain>(
  (ref) => Brain(
    ref.watch(appDatabaseProvider),
    enabled: () => ref.read(brainEnabledProvider),
    online: () => ref.read(isOnlineProvider),
    now: ref.watch(brainClockProvider),
    // the bac cap (spec 3.2) uses the brain's bac_date, else app_config.bac_date; no date = no cap
    bacDay: () => brainBacDayOf(ref.read(catalogValueProvider)?.config ?? const {}, ref.read(brainSwitchProvider)).day,
  ),
);

/// The Supabase login token for kl-brain (null = signed out).
final brainTokenProvider = Provider<String? Function()>(
  (ref) =>
      () => ref.read(authRepositoryProvider).session?.accessToken,
);

/// Replaced in tests.
final brainPostProvider = Provider<BrainPost>((ref) => defaultBrainPost);

final brainUploaderProvider = Provider<BrainUploader>(
  (ref) => BrainUploader(
    brain: ref.watch(brainProvider),
    prefs: ref.watch(sharedPrefsProvider),
    baseUrl: () => ref.read(brainUrlProvider),
    token: ref.watch(brainTokenProvider),
    freshToken: () => ref.read(authRepositoryProvider).freshAccessToken(),
    post: ref.watch(brainPostProvider),
    now: ref.watch(brainClockProvider),
    // unsent events are only dropped when the phone is nearly full
    freeBytes: readFreeBytes,
  ),
);

final brainBackupProvider = Provider<BrainBackup>(
  (ref) => BrainBackup(
    brain: ref.watch(brainProvider),
    prefs: ref.watch(sharedPrefsProvider),
    rpc: () => ref.read(brainRpcProvider),
    build: () => int.tryParse(ref.read(packageInfoProvider).value?.buildNumber ?? ''),
    now: ref.watch(brainClockProvider),
  ),
);

/// The brain's background work, called by SyncTriggers (with every sync and
/// when the app goes to the background). Off = only the once-a-day switch
/// check. Never throws, never blocks a screen.
class BrainRunner {
  BrainRunner(this._ref);

  final Ref _ref;
  bool _busy = false;

  /// [background]: the app is going to the background (upload now, backup
  /// if something changed).
  Future<void> tick({bool background = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      await _ref.read(brainSwitchProvider.notifier).refresh();
      final brain = _ref.read(brainProvider);
      if (!brain.on) return;
      // stage 3a: the Home order switch (once a day, brain on only)
      await _ref.read(brainHomeSwitchProvider.notifier).refresh();
      final backup = _ref.read(brainBackupProvider);
      // fresh install: what the server kept comes back BEFORE the boxes move
      final restored = await backup.restoreOnce();
      if (restored != 'error') await brain.ensureMigrated();
      // a new or edited bac date re-caps the cards once (spec 3.2)
      await brain.recapForBac();
      await _ref.read(brainUploaderProvider).run(force: background);
      await backup.run(force: background);
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain tick');
    } finally {
      _busy = false;
    }
  }
}

final brainRunnerProvider = Provider<BrainRunner>(BrainRunner.new);
