import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/sync_triggers.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/push/push_registration.dart';
import 'package:kampuslink/data/reminders/exact_reminders.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show notifV2Provider;

/// ANR fix: the notification planning (plugin calls) never runs while the
/// app opens: only a moment after the first frame, and once.

final _log = <String>[];

class _Reminders extends ReminderController {
  @override
  ReminderState? build() => null;

  @override
  Future<void> start() async => _log.add('reminders.start');

  @override
  Future<void> refreshPlan() async => _log.add('reminders.refreshPlan');

  @override
  Future<void> appOpened() async {}

  @override
  Future<void> syncWithServer() async {}
}

class _Exact extends ExactRemindersController {
  @override
  Future<void> start() async => _log.add('exact.start');

  @override
  Future<void> recheckExact() async {}
}

class _Sync extends SyncController {
  @override
  Future<void> syncNow({bool force = false, bool auto = false}) async {}
}

class _LowEnd extends DeviceLowEnd {
  @override
  bool build() => false;
}

void main() {
  testWidgets('reminders start 1 s after the first frame, once', (t) async {
    _log.clear();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          isSignedInProvider.overrideWithValue(true),
          deviceLowEndProvider.overrideWith(_LowEnd.new),
          syncControllerProvider.overrideWith(_Sync.new),
          reminderControllerProvider.overrideWith(_Reminders.new),
          exactRemindersProvider.overrideWith(_Exact.new),
          pushTokenSyncProvider.overrideWithValue(() async {}),
          phase2FlagsProvider.overrideWithValue(const Phase2Flags()),
          // the old (1.4.x) path; Notifications V2: test/features/notif_v2_ui_test.dart
          notifV2Provider.overrideWithValue(false),
        ],
        child: const SyncTriggers(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(),
          ),
        ),
      ),
    );
    // first frame drawn: nothing planned yet
    expect(_log, isEmpty);
    await t.pump(const Duration(milliseconds: 900));
    expect(_log, isEmpty);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(_log, ['reminders.start', 'exact.start']);
    // more frames (screen builds) never plan again
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(_log, ['reminders.start', 'exact.start']);
    await t.pumpWidget(const SizedBox()); // dispose: timers cancelled
  });
}
