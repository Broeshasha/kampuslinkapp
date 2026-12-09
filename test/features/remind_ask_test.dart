import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/reminders/nb_reminder_runner.dart'
    show algiersHm;
import 'package:kampuslink/data/reminders/phone_power.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart'
    show algiersToUtc;
import 'package:kampuslink/features/reminders/exact_ask.dart';

/// «Allow Fhemt to remind you» (founder 5 Dec): asked once, only for what is
/// missing, never when unknown.
void main() {
  ({bool exact, bool battery, bool autoStart})? plan({
    bool? exact = true,
    bool exactAsked = false,
    bool? optimised = false,
    bool batteryAsked = false,
    String brand = 'samsung',
  }) => remindAskPlan(
    exactAllowed: exact,
    exactAsked: exactAsked,
    optimised: optimised,
    batteryAsked: batteryAsked,
    brand: brand,
  );

  test('all fine or unknown: no sheet', () {
    expect(plan(), isNull);
    expect(plan(exact: null, optimised: null), isNull);
  });

  test('battery optimised: battery part; auto-start line on budget brands', () {
    expect(plan(optimised: true), (
      exact: false,
      battery: true,
      autoStart: false,
    ));
    expect(plan(optimised: true, brand: 'tecno tecno mobile limited'), (
      exact: false,
      battery: true,
      autoStart: true,
    ));
    expect(plan(optimised: true, brand: 'villaon')!.autoStart, isTrue);
  });

  test('exact refused + optimised: ONE sheet with both parts', () {
    expect(plan(exact: false, optimised: true), (
      exact: true,
      battery: true,
      autoStart: false,
    ));
  });

  test('each part asked once, never again (no nag)', () {
    expect(plan(optimised: true, batteryAsked: true), isNull);
    expect(plan(exact: false, exactAsked: true), isNull);
    expect(plan(exact: false, exactAsked: true, optimised: true), (
      exact: false,
      battery: true,
      autoStart: false,
    ));
  });

  test('budget brands', () {
    for (final b in ['Infinix', 'itel', 'TECNO', 'Xiaomi Redmi', 'condor']) {
      expect(needsAutoStart(b), isTrue, reason: b);
    }
    expect(needsAutoStart('google'), isFalse);
    expect(needsAutoStart(''), isFalse);
  });

  test('Algiers clock for the reminder time (UTC+1, no summer time)', () {
    // 20:20 Algiers = 19:20 UTC, in winter and in summer
    expect(
      algiersToUtc(2026, 12, 5, 20, 20),
      DateTime.utc(2026, 12, 5, 19, 20),
    );
    expect(algiersToUtc(2027, 6, 1, 20, 20), DateTime.utc(2027, 6, 1, 19, 20));
    expect(algiersHm(DateTime.utc(2026, 12, 5, 19, 20)), '20:20');
  });
}
