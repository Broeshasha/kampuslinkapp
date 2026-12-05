import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoStreak extends StreakController {
  @override
  Future<StreakInfo?> build() async => null;

  @override
  Future<void> refresh() async {}
}

void main() {
  test('rules: actions open stages, and days since install open them too', () {
    const r = UnlockRules();
    expect(r.byAction(daily5Done: false, studyDays: 0, streak: 0), 1);
    expect(r.byAction(daily5Done: true, studyDays: 1, streak: 1), 2);
    expect(r.byAction(daily5Done: true, studyDays: 2, streak: 2), 3);
    expect(r.byAction(daily5Done: true, studyDays: 3, streak: 3), 4);
    expect(r.byAction(daily5Done: true, studyDays: 7, streak: 7), 5);
    expect(r.byTime(0), 1);
    expect(r.byTime(1), 2);
    expect(r.byTime(3), 3);
    expect(r.byTime(7), 4);
    expect(r.byTime(14), 5);
    final c = UnlockRules.fromConfig({'streak_for_4': 2, 'fallback_days': {'3': 5}});
    expect(c.streakFor4, 2);
    expect(c.fallbackDays[3], 5);
    expect(c.fallbackDays[2], 1); // not given: the default
  });

  ProviderContainer make(SharedPreferences prefs) => ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      streakProvider.overrideWith(_NoStreak.new),
    ],
  );

  test('a fresh install walks stages 1-3 in a simulated week (debug time travel)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    UnlockController.debugDaysOffset = 0;
    await initUnlock(prefs, now: DateTime.now());
    final c = make(prefs);
    addTearDown(c.dispose);
    expect(c.read(unlockProvider).stage, 1);
    expect(c.read(unlockProvider).has(2), isFalse); // hidden, not greyed

    await c.read(unlockProvider.notifier).daily5Done(); // day 0: first Daily 5
    expect(c.read(unlockProvider).stage, 2);
    expect(c.read(unlockProvider).newStage, 2);
    c.read(unlockProvider.notifier).newShown();
    expect(c.read(unlockProvider).newStage, isNull);

    UnlockController.debugDaysOffset = 1; // day 1: a 2nd study day
    await c.read(unlockProvider.notifier).studied();
    expect(c.read(unlockProvider).stage, 3);

    UnlockController.debugDaysOffset = 7; // a week later, no streak: stage 4 opens by time
    await c.read(unlockProvider.notifier).evaluate();
    expect(c.read(unlockProvider).stage, 4);
    UnlockController.debugDaysOffset = 0;
  });

  test('an existing student (signed in before this version) sees everything', () async {
    SharedPreferences.setMockInitialValues({'auth_last_uid': 'u1'});
    final prefs = await SharedPreferences.getInstance();
    await initUnlock(prefs);
    final c = make(prefs);
    addTearDown(c.dispose);
    expect(c.read(unlockProvider).everything, isTrue);
    expect(c.read(unlockProvider).has(5), isTrue);
  });

  test('"Show me everything" opens all at once', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await initUnlock(prefs);
    final c = make(prefs);
    addTearDown(c.dispose);
    expect(c.read(unlockProvider).has(3), isFalse);
    await c.read(unlockProvider.notifier).showEverything(true);
    expect(c.read(unlockProvider).has(5), isTrue);
  });
}
