import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Live phone session 8 Dec: every syncNow crashed with
/// CircularDependencyError (ServerStatsController). serverStatsProvider
/// watches the sync (lastSyncedAt) and the sync invalidated it after
/// app_open. The app_open `me` step must not do that any more.
void main() {
  test('app_open me: stats shown, no provider loop', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        kampusApiProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    // the Home header / Profile keep the stats alive (they watch the sync)
    final sub = container.listen(serverStatsProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read().value, isNull);

    await container
        .read(syncControllerProvider.notifier)
        .applyMe({'xp': 42, 'current_streak': 3, 'track': 'bac'});

    expect(sub.read().value?['xp'], 42);
    expect(sub.read().value?['current_streak'], 3);
  });

  test('the old way (invalidate from the sync) IS a loop', () async {
    // Proof that the test above covers the crash: the same container
    // throws when the sync invalidates the stats it is watched by.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        kampusApiProvider.overrideWithValue(null),
        syncControllerProvider.overrideWith(_OldSync.new),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(serverStatsProvider, (_, _) {});
    addTearDown(sub.close);
    expect(
      () => (container.read(syncControllerProvider.notifier) as _OldSync)
          .oldInvalidate(),
      // riverpod does not export CircularDependencyError: match its text
      throwsA(
        predicate((e) => '$e'.contains('Circular dependency detected')),
      ),
    );
  });
}

class _OldSync extends SyncController {
  void oldInvalidate() => ref.invalidate(serverStatsProvider);
}
