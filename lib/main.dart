import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/install_referrer.dart';
import 'core/auth/auth_controller.dart';
import 'core/device/device_class.dart';
import 'core/diag/base_client.dart';
import 'core/diag/net_log.dart';
import 'core/errors/crash_context.dart';
import 'core/errors/error_handlers.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/l10n/locale_controller.dart';
import 'core/logging/logger.dart';
import 'core/logging/startup_trace.dart';
import 'core/net/http_timeouts.dart';
import 'core/supabase/supabase_bootstrap.dart';
import 'data/core_loop/core_loop_repository.dart' show PrefsCoreLoopCache;
import 'data/reminders/exact_reminders.dart'
    show exactRemindersProvider, registerNbPushHandler;
import 'data/push/push_registration.dart' show pushTokenSyncProvider;
import 'data/notif_v2/notif_channels.dart';
import 'data/notif_v2/notif_push.dart' show wireNotifPush;
import 'data/unlock/unlock_stages.dart';
import 'core/theme/font_licenses.dart';
import 'data/providers.dart';
import 'ui/fhemt/haptics.dart';
import 'ui/fhemt/sounds.dart';
import 'render/lesson_image_cache.dart';

/// Before the first frame: only the phone settings. The local database
/// opens in parallel; Supabase and Firebase start in the background, so
/// the network never delays Home. The student remembered on the phone is
/// signed in from the first frame.
void main() {
  // every package:http client (Supabase, CDN, Workers) records host,
  // status and time (founder diagnostics; debug log)
  http.runWithClient(_main, () => LoggingClient(baseHttpClient()));
}

void _main() {
  runZonedGuarded(() async {
    startupTrace.mark('main');
    WidgetsFlutterBinding.ensureInitialized();
    installErrorHandlers();
    installHttpTimeouts(); // connect <= 8 s on poor networks
    registerFontLicenses();
    final prefs = await SharedPreferences.getInstance();
    await initUnlock(prefs); // job 7: before any sign-in
    GameSounds.init(prefs); // Settings: game sounds on / off
    Haptics.init(prefs); // Settings: vibration on / off
    startupTrace.mark('settings read');
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    container.read(backendStartingProvider.notifier).set(true);
    // Notifications V2: the old build's local reminders / alarms / jobs are
    // cancelled once, then the 5 channels (study_v3 ...) are (re)created at
    // EVERY start, before Firebase, in the app's current language
    if (kNotifV2) {
      unawaited(
        notifStartup(
          prefs,
          container.read(notifPlatformProvider),
          currentNotifLang(container.read(localeControllerProvider)),
        ),
      );
    }
    // weak phone -> lite look (last run's answer is used at once; the
    // fresh one replaces it in a few ms)
    unawaited(container.read(deviceLowEndProvider.notifier).detect());
    unawaited(
      container
          .read(appDatabaseProvider)
          .warmUp()
          .then(
            (_) => startupTrace.mark('database open'),
            onError: (Object error, StackTrace stack) =>
                appLog.error(error, stack, reason: 'database warm-up'),
          ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      startupTrace.mark('first frame');
      // crash reports carry the Supabase uid only (never a name/email)
      container.listen(
        authControllerProvider.select((a) => a.userId),
        (_, id) => CrashContext.setUser(id),
        fireImmediately: true,
      );
      // housekeeping a few seconds after Home is up
      Timer(const Duration(seconds: 6), () {
        // saved lesson pictures: 50 MB cap (25 MB in lite), oldest first
        LessonImageCache.cap = container.read(liteLookProvider)
            ? LessonImageCache.capBytesLite
            : LessonImageCache.capBytes;
        unawaited(LessonImageCache.trim().catchError((Object _) => 0));
        unawaited(
          PrefsCoreLoopCache.prune(
            prefs,
            DateTime.now(),
          ).catchError((Object _) => 0),
        );
      });
      unawaited(
        initFirebase(
          onLate: () {
            if (kNotifV2) wireNotifPush(container);
          },
        ).then((_) {
          startupTrace.mark('firebase ready');
          if (kNotifV2) {
            // banner while open, taps (also cold start, offline, before
            // sign-in), token refresh, the token itself, old topics dropped
            wireNotifPush(container);
            return;
          }
          registerNbPushHandler(); // Night Battle FCM backup (data message)
          // topics skipped by a run that came before Firebase: now
          unawaited(
            container.read(exactRemindersProvider.notifier).firebaseReady(),
          );
          // D16: the token upload skipped before Firebase was up: now
          unawaited(
            container.read(pushTokenSyncProvider)().catchError((Object _) {}),
          );
        }),
      );
    });
    runApp(
      UncontrolledProviderScope(
        container: container,
        child: const KampusLinkApp(),
      ),
    );
    startupTrace.mark('runApp');
    unawaited(_startBackend(container));
    unawaited(readInstallReferrer(prefs));
  }, (error, stack) => appLog.error(error, stack, reason: 'zone'));
}

/// The client is set BEFORE the "starting" flag goes down, so the student
/// is never signed out in between. Firebase starts after the first frame.
Future<void> _startBackend(ProviderContainer container) async {
  final supabase = await initSupabase();
  startupTrace.mark('supabase ready');
  container.read(supabaseClientProvider.notifier).set(supabase);
  container.read(backendStartingProvider.notifier).set(false);
}
