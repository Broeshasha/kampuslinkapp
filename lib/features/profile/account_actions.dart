import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_repository.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart';
import '../../data/brain/brain_providers.dart' show brainBackupProvider;
import '../../data/local_data.dart';
import '../../data/providers.dart';

export '../../data/local_data.dart' show keptPrefs, wipeLocalData;

/// Sign out (B01): send the work still waiting (one try, 15 s), end the
/// session, then
/// wipe the phone. If work could not be sent (offline) the data stays: the
/// same student gets it back at the next sign-in; another student's
/// sign-in wipes it before anything is sent. Never throws.
Future<void> signOutEverywhere(WidgetRef ref) async {
  final db = ref.read(appDatabaseProvider);
  final prefs = ref.read(sharedPrefsProvider);
  final outbox = ref.read(outboxRepositoryProvider);
  final outboxSync = ref.read(outboxSyncProvider);
  final backup = ref.read(brainBackupProvider);
  // Read everything now: the page is gone once the sign-out lands.
  final auth = ref.read(authRepositoryProvider);
  if (outboxSync != null) {
    await guard(() => outboxSync.flush().timeout(const Duration(seconds: 15)));
  }
  // the brain's state of the last hours (nothing changed / off = no call)
  await guard(() => backup.run(leaving: true).timeout(const Duration(seconds: 10)));
  await guard(auth.signOut);
  final pending = await guard(() => outbox.watchPendingCount().first);
  if (pending case Ok(:final value) when value == 0) {
    await guard(() => wipeLocalData(db, prefs));
  }
}

/// delete_my_account (store policy), then wipe the phone and sign out.
/// Returns the failure when the server refused or was unreachable.
Future<AppFailure?> deleteAccount(WidgetRef ref) async {
  final api = ref.read(kampusApiProvider);
  if (api == null) return const OfflineFailure();
  final db = ref.read(appDatabaseProvider);
  final prefs = ref.read(sharedPrefsProvider);
  final auth = ref.read(authRepositoryProvider);
  final result = await guard(api.deleteMyAccount);
  if (result case Err(:final failure)) return failure;
  await guard(() => wipeLocalData(db, prefs));
  await guard(auth.signOut);
  return null;
}
