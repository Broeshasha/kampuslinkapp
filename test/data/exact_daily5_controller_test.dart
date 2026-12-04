import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/catalog/catalog.dart' show isBacProvider;
import 'package:kampuslink/data/catalog/catalog.dart' show isBacProvider;
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reminders_test.dart' show FakeNotifier;

/// Monday 2 Nov 2026 [h]:[m] Algiers.
DateTime _mon(int h, [int m = 0]) => algiersToUtc(2026, 11, 2, h, m);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late FakeNotifier phone;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    phone = FakeNotifier();
  });
  tearDown(() => db.close());

  Future<ProviderContainer> make({
    required bool exact,
    String time = '20:30',
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues({
      reminderStateKey: jsonEncode(
        ReminderState(enabled: true, studyTime: time).toJson(),
      ),
      ...prefs,
    });
    final p = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(p),
        appDatabaseProvider.overrideWithValue(db),
        reminderNotifierProvider.overrideWithValue(phone),
        reminderClockProvider.overrideWithValue(() => _mon(10)),
        currentSemesterProvider.overrideWithValue(null),
        isBacProvider.overrideWithValue(false),
        phase2FlagsProvider.overrideWithValue(
          Phase2Flags(exactReminders: exact),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  final done = {
    'daily5_progress': jsonEncode({
      'day': '2026-11-02',
      'answers': [0, 0, 0, 0, 0],
      'done': true,
      'score': 5,
    }),
  };

  test("switch off: today's reminder even after Daily 5 (as before)", () async {
    final c = await make(exact: false, prefs: done);
    await c.read(reminderControllerProvider.notifier).refreshPlan();
    expect(phone.scheduled.first.at, _mon(20, 30));
  });

  test("switch on: today's Daily 5 done -> first reminder tomorrow", () async {
    final c = await make(exact: true, prefs: done);
    await c.read(reminderControllerProvider.notifier).refreshPlan();
    expect(phone.scheduled.first.at, _mon(20, 30).add(const Duration(days: 1)));
  });

  test('switch on: not done -> today at the exact slot', () async {
    final c = await make(exact: true);
    await c.read(reminderControllerProvider.notifier).refreshPlan();
    expect(phone.scheduled.first.at, _mon(20, 30));
  });

  test(
    'switch on: a late custom time keeps the 21:30 rule (not lost)',
    () async {
      final c = await make(exact: true, time: '23:00');
      await c.read(reminderControllerProvider.notifier).refreshPlan();
      expect(phone.scheduled.first.at, _mon(21, 30));
    },
  );
}
