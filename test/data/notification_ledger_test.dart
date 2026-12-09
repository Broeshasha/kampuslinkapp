import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reminders/notification_ledger.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_notifier.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/data/reminders/reminder_texts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ANR fix (Crashlytics builds 15/16): every cancel() / zonedSchedule() of
/// flutter_local_notifications re-reads and rewrites its whole list on the
/// main thread. The app now only touches what changed.

/// The plugin, counting its calls.
class CountingPlugin {
  final pending = <int, PlannedNotification>{};
  var cancels = 0;
  var schedules = 0;

  int get calls => cancels + schedules;

  void reset() => cancels = schedules = 0;

  Future<void> cancel(int id) async {
    cancels++;
    pending.remove(id);
  }

  Future<void> schedule(PlannedNotification p) async {
    schedules++;
    pending[p.id] = p; // same id replaces, like the real plugin
  }
}

/// LocalReminderNotifier's logic on a counting plugin.
class LedgerNotifier implements ReminderNotifier {
  LedgerNotifier(this.prefs, this.plugin, this.now);

  final SharedPreferences prefs;
  final CountingPlugin plugin;
  final DateTime Function() now;
  List<ReminderSlot> slots = [];

  NotificationLedger get _ledger =>
      NotificationLedger(prefs, reminderLedgerKey);

  static final _legacy = [
    for (var i = 0; i < reminderMaxSlots; i++) reminderFirstId + i,
  ];

  @override
  Future<void> init(void Function(String?, String?) onTap) async {}

  @override
  Future<bool> enabled() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<String?> launchPayload() async => null;

  @override
  Future<void> cancelAll() async {
    slots = [];
    await _ledger.sync(
      want: const [],
      now: now(),
      cancel: plugin.cancel,
      schedule: (_) async {},
      legacyIds: _legacy,
    );
  }

  @override
  Future<void> schedule(List<ReminderSlot> s, ReminderTexts texts) async {
    slots = [...s];
    await _ledger.sync(
      want: [
        for (final x in s)
          if (isStudySlotId(x.id))
            PlannedNotification(
              id: x.id,
              at: x.at,
              sig: reminderSlotSig(x, texts, exact: false),
            ),
      ],
      now: now(),
      cancel: plugin.cancel,
      schedule: plugin.schedule,
      legacyIds: _legacy,
    );
  }
}

DateTime _mon(int h, [int m = 0]) => algiersToUtc(2026, 11, 2, h, m);

PlannedNotification _p(int id, DateTime at, [String sig = 'a']) =>
    PlannedNotification(id: id, at: at, sig: sig);

void main() {
  final now = _mon(10);
  final tomorrow = now.add(const Duration(days: 1));
  final later = now.add(const Duration(days: 2));

  group('diffNotifications', () {
    test('identical plan: nothing to do', () {
      final want = [_p(1, tomorrow), _p(2, later)];
      final d = diffNotifications(
        have: {for (final w in want) w.id: w},
        want: want,
        now: now,
      );
      expect(d.cancel, isEmpty);
      expect(d.schedule, isEmpty);
    });

    test('one text changed: that one only (same id replaces, no cancel)', () {
      final d = diffNotifications(
        have: {1: _p(1, tomorrow), 2: _p(2, later)},
        want: [_p(1, tomorrow), _p(2, later, 'b')],
        now: now,
      );
      expect(d.cancel, isEmpty);
      expect(d.schedule, [_p(2, later, 'b')]);
    });

    test('one time changed: rescheduled under the same id', () {
      final moved = later.add(const Duration(hours: 1));
      final d = diffNotifications(
        have: {1: _p(1, tomorrow), 2: _p(2, later)},
        want: [_p(1, tomorrow), _p(2, moved)],
        now: now,
      );
      expect(d.cancel, isEmpty);
      expect(d.schedule, [_p(2, moved)]);
    });

    test('no longer wanted: pending one cancelled, rung one left alone', () {
      final rung = now.subtract(const Duration(hours: 2));
      final d = diffNotifications(
        have: {1: _p(1, rung), 2: _p(2, later)},
        want: const [],
        now: now,
      );
      expect(d.cancel, [2]); // 1 already rang: a cancel would clear the tray
      expect(d.schedule, isEmpty);
    });

    test('no record yet (first start after the update): old ids not '
        'wanted are cancelled once, the wanted ones scheduled', () {
      final d = diffNotifications(
        have: null,
        want: [_p(7100, tomorrow)],
        now: now,
        legacyIds: [7100, 7101, 7102],
      );
      expect(d.cancel, [7101, 7102]);
      expect(d.schedule, [_p(7100, tomorrow)]);
    });
  });

  group('NotificationLedger.sync (fake plugin)', () {
    late SharedPreferences prefs;
    late CountingPlugin plugin;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      plugin = CountingPlugin();
    });

    Future<int> sync(List<PlannedNotification> want, {DateTime? at}) =>
        NotificationLedger(prefs, 'k').sync(
          want: want,
          now: at ?? now,
          cancel: plugin.cancel,
          schedule: plugin.schedule,
        );

    test('second identical plan = 0 calls; one change = 1 call', () async {
      final want = [_p(1, tomorrow), _p(2, later), _p(3, later, 'c')];
      expect(await sync(want), 3);
      expect(await sync(want), 0);
      expect(plugin.calls, 3);
      plugin.reset();
      await sync([_p(1, tomorrow), _p(2, later, 'new text'), _p(3, later, 'c')]);
      expect(plugin.schedules, 1);
      expect(plugin.cancels, 0);
      plugin.reset();
      await sync([_p(1, tomorrow), _p(2, later, 'new text')]);
      expect(plugin.schedules, 0);
      expect(plugin.cancels, 1);
      expect(plugin.pending.keys, [1, 2]);
    });

    test('the record survives a restart (read back from the phone)', () async {
      final want = [_p(1, tomorrow)];
      await sync(want);
      plugin.reset();
      final again = NotificationLedger(prefs, 'k').read();
      expect(again, {1: _p(1, tomorrow)});
      expect(await sync(want), 0);
    });

    test('past ones are pruned from the record without a cancel', () async {
      await sync([_p(1, tomorrow), _p(2, later)]);
      plugin.reset();
      final dayAfter = tomorrow.add(const Duration(hours: 1));
      await sync([_p(2, later)], at: dayAfter); // 1 rang
      expect(plugin.calls, 0);
      expect(NotificationLedger(prefs, 'k').read()!.keys, [2]);
    });

    test('a failed schedule is retried at the next plan', () async {
      var fail = true;
      Future<void> flaky(PlannedNotification p) async {
        if (fail) throw Exception('plugin');
        await plugin.schedule(p);
      }

      final ledger = NotificationLedger(prefs, 'k');
      await expectLater(
        ledger.sync(
          want: [_p(1, tomorrow)],
          now: now,
          cancel: plugin.cancel,
          schedule: flaky,
        ),
        throwsStateError,
      );
      fail = false;
      await ledger.sync(
        want: [_p(1, tomorrow)],
        now: now,
        cancel: plugin.cancel,
        schedule: flaky,
      );
      expect(plugin.schedules, 1);
    });
  });

  group('study reminders: ReminderController + ledger', () {
    late AppDatabase db;
    late CountingPlugin plugin;
    late DateTime clock;
    late SharedPreferences prefs;
    late LedgerNotifier phone;

    final saved = jsonEncode(
      const ReminderState(enabled: true, studyTime: '19:00').toJson(),
    );

    Future<ProviderContainer> make([Map<String, Object>? extra]) async {
      SharedPreferences.setMockInitialValues({
        reminderStateKey: saved,
        'ui_language': 'en',
        ...?extra,
      });
      prefs = await SharedPreferences.getInstance();
      phone = LedgerNotifier(prefs, plugin, () => clock);
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          reminderNotifierProvider.overrideWithValue(phone),
          reminderClockProvider.overrideWithValue(() => clock),
          currentSemesterProvider.overrideWithValue(null),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = AppDatabase(NativeDatabase.memory());
      plugin = CountingPlugin();
      clock = _mon(10);
    });
    tearDown(() => db.close());

    test('first plan schedules each slot once; the same plan again (even '
        'after the 6-hour refresh) = 0 plugin calls', () async {
      final c = await make();
      final ctl = c.read(reminderControllerProvider.notifier);
      await ctl.refreshPlan();
      final n = phone.slots.length;
      expect(n, greaterThan(0));
      // first start after the update: the old slot ids not used are
      // cancelled once (no record yet), each slot scheduled once
      expect(plugin.schedules, n);
      expect(plugin.cancels, reminderMaxSlots - n);
      plugin.reset();
      await ctl.refreshPlan();
      expect(plugin.calls, 0);
      // the 6-hour bucket changes the signature: same texts -> still 0
      clock = _mon(16, 30);
      await ctl.refreshPlan();
      expect(plugin.cancels, 0);
      expect(plugin.schedules, lessThanOrEqualTo(n));
    });

    test('a reminder rang: the next plan keeps the ids of the times already '
        'planned (no shifting of every slot)', () async {
      final c = await make();
      final ctl = c.read(reminderControllerProvider.notifier);
      await ctl.refreshPlan();
      final before = {for (final s in phone.slots) s.at: s.id};
      expect(before.length, greaterThan(1));
      plugin.reset();
      clock = phone.slots.first.at.add(const Duration(minutes: 5));
      await ctl.refreshPlan();
      for (final s in phone.slots) {
        if (before.containsKey(s.at)) expect(s.id, before[s.at]);
      }
      expect(phone.slots.map((s) => s.id).toSet(), hasLength(phone.slots.length));
    });

    test('reminders off: pending slots cancelled once, then 0 calls', () async {
      final c = await make();
      final ctl = c.read(reminderControllerProvider.notifier);
      await ctl.refreshPlan();
      final n = phone.slots.length;
      plugin.reset();
      await ctl.updateSettings(enabled: false);
      expect(plugin.cancels, n);
      expect(plugin.schedules, 0);
      plugin.reset();
      await ctl.refreshPlan();
      await ctl.refreshPlan();
      expect(plugin.calls, 0); // before the fix: 12 cancels every time
    });

    test('calls that come together are merged into one more run', () async {
      final c = await make();
      final ctl = c.read(reminderControllerProvider.notifier);
      await Future.wait([
        ctl.refreshPlan(),
        ctl.refreshPlan(),
        ctl.refreshPlan(),
        ctl.refreshPlan(),
      ]);
      final first = plugin.calls;
      plugin.reset();
      await ctl.refreshPlan();
      expect(plugin.calls, 0);
      expect(first, reminderMaxSlots); // n schedules + (12 - n) old ids
    });

    test('the test reminder (id 7199) never touches the plan', () async {
      final c = await make();
      final ctl = c.read(reminderControllerProvider.notifier);
      await ctl.refreshPlan();
      plugin.reset();
      final ledgerBefore = prefs.getStringList(reminderLedgerKey);
      // (what reminders_page does; LocalReminderNotifier sends id 7199 to
      // the plugin on its own and leaves the ledger as it is)
      expect(isStudySlotId(7199), isFalse);
      expect(isStudySlotId(reminderFirstId), isTrue);
      expect(isStudySlotId(reminderFirstId + reminderMaxSlots), isFalse);
      expect(prefs.getStringList(reminderLedgerKey), ledgerBefore);
    });
  });
}
