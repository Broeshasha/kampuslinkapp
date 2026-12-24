import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/sync_triggers.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/logging/logger.dart';
import 'package:kampuslink/core/supabase/supabase_bootstrap.dart';
import 'package:kampuslink/data/brain/brain_providers.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show notifV2Provider;
import 'package:kampuslink/data/notif_v2/notif_push.dart';
import 'package:kampuslink/data/push/push_registration.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Crashlytics 1.4.1+20: "Tried to read the state of an uninitialized
/// provider" at start. The order on the phone: Home is up, Supabase becomes
/// ready -> the sync listener flushes the notification events -> that BUILDS
/// notifApiProvider -> its ref.watch(kampusApiProvider) wakes the
/// "backend ready" listener -> token sync -> reads notifApiProvider while it
/// is still being built. Real providers here; only the edges are fakes.

class _Sync extends SyncController {
  @override
  Future<void> syncNow({bool force = false, bool auto = false}) async {}
}

/// The once-a-day brain check has already run today (every app start after the
/// first one of the day). On the first start it wakes the backend earlier,
/// which hid this crash.
class _BrainDoneToday extends BrainRunner {
  _BrainDoneToday(super.ref);
  @override
  Future<void> tick({bool background = false}) async {}
}

class _LowEnd extends DeviceLowEnd {
  _LowEnd(this.low);
  final bool low;
  @override
  bool build() => low;
}

class _Auth extends AuthController {
  @override
  AuthView build() => const AuthView.user('u1');
}

class _Sink implements CrashSink {
  final errors = <({Object error, bool fatal})>[];
  @override
  void log(String message) {}
  @override
  void record(Object error, StackTrace? stack, {required bool fatal, String? reason}) =>
      errors.add((error: error, fatal: fatal));
}

Future<ProviderContainer> _start(WidgetTester t, {required bool lowEnd}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      isSignedInProvider.overrideWithValue(true),
      isOnlineProvider.overrideWithValue(true),
      authControllerProvider.overrideWith(_Auth.new),
      deviceLowEndProvider.overrideWith(() => _LowEnd(lowEnd)),
      syncControllerProvider.overrideWith(_Sync.new),
      brainRunnerProvider.overrideWith(_BrainDoneToday.new),
      phase2FlagsProvider.overrideWithValue(const Phase2Flags()),
      notifV2Provider.overrideWithValue(true),
    ],
  );
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: const SyncTriggers(
        child: Directionality(textDirection: TextDirection.ltr, child: SizedBox()),
      ),
    ),
  );
  return c;
}

void main() {
  // made and closed outside the tests' fake clock (closing it inside hangs)
  late SupabaseClient client;
  setUpAll(() => client = SupabaseClient('http://127.0.0.1:1', 'test-key'));
  tearDownAll(() => client.dispose());

  for (final lowEnd in [true, false]) {
    testWidgets('Supabase ready at start: no ProviderException (weak phone: $lowEnd)', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final sink = _Sink();
      appLog.sink = sink;
      final c = await _start(t, lowEnd: lowEnd);
      Object? thrown;
      try {
        // what main._startBackend does
        c.read(supabaseClientProvider.notifier).set(client);
        await t.pump();
        await t.pump(const Duration(milliseconds: 10));
        thrown = t.takeException();
        expect(c.read(notifApiProvider), isNotNull);
      } finally {
        await t.pumpWidget(const SizedBox());
        c.dispose();
        await t.pump(const Duration(seconds: 40));
        appLog.sink = null;
        debugDefaultTargetPlatformOverride = null;
      }
      expect(thrown, isNull);
      expect([for (final e in sink.errors) '${e.error}'], isEmpty);
    });
  }

  testWidgets('a broken provider never escapes: token sync and event flush log a non-fatal', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final sink = _Sink();
    appLog.sink = sink;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isOnlineProvider.overrideWithValue(true),
        authControllerProvider.overrideWith(_Auth.new),
        notifV2Provider.overrideWithValue(true),
        notifApiProvider.overrideWith((ref) => throw StateError('broken')),
      ],
    );
    try {
      await c.read(pushTokenSyncProvider)();
      await c.read(notifTokenSyncProvider)();
      await c.read(notifEventsProvider).flush();
    } finally {
      c.dispose();
      appLog.sink = null;
      debugDefaultTargetPlatformOverride = null;
    }
    expect(sink.errors, hasLength(3));
    expect(sink.errors.every((e) => !e.fatal), isTrue);
  });
}
