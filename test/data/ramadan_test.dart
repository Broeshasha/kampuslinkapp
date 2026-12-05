import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/reminders/ramadan.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart' show reminderSlotTimes;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final file = (jsonDecode(
    File('tools/autopilot/data/ramadan.json').readAsStringSync(),
  ) as Map).cast<String, dynamic>();
  final cfg = RamadanConfig(file);

  test('the estimate: 8 Feb - 9 Mar 2027, the founder rules', () {
    expect(cfg.estimated, isTrue);
    expect(cfg.on(DateTime(2027, 2, 7)), isNull);
    expect(cfg.on(DateTime(2027, 3, 10)), isNull);
    expect(cfg.on(DateTime(2027, 3, 9)), isNotNull);
    final d = cfg.on(DateTime(2027, 2, 8))!;
    expect(d.nightFrom, 23 * 60 + 30);
    expect(d.nbStart, 21 * 60 + 45);
    expect(d.nbStart - d.nbReminderBefore, 21 * 60 + 35);
    expect((d.maghribBefore, d.maghribAfter), (30, 30));
    expect(d.slotMinuteFor('18:30'), 21 * 60 + 15);
    expect(d.slotMinuteFor('20:30'), 22 * 60 + 15);
    expect(d.slotMinuteFor('21:30'), 22 * 60 + 45);
    expect(d.slotMinuteFor('19:00'), isNull); // own time: unchanged
  });

  test("the normal slot times are the app's slot times", () {
    expect(normalSlotTimes, reminderSlotTimes);
  });

  test('broken or switched-off setting = normal rules (never throws)', () {
    final d = DateTime(2027, 2, 15);
    expect(RamadanConfig({...file, 'enabled': false}).on(d), isNull);
    expect(RamadanConfig({...file, 'from': '8 Feb'}).on(d), isNull);
    expect(RamadanConfig({...file, 'to': null}).on(d), isNull);
    final bad = RamadanConfig({
      ...file,
      'night_quiet_from': '25:99',
      'maghrib_quiet_after': 'x',
      'nb_start': 2145,
      'daily5_slots': 5,
    }).on(d)!;
    expect(bad.nightFrom, 22 * 60);
    expect(bad.maghribAfter, 30);
    expect(bad.nbStart, 20 * 60 + 30);
    expect(bad.slots, isEmpty);
    expect(RamadanConfig.fromJson('x'), isNull);
  });

  test('phone cache: save, read, removed when the server has none', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(RamadanConfig.read(prefs), isNull);
    await RamadanConfig.save(prefs, file);
    expect(RamadanConfig.read(prefs)!.on(DateTime(2027, 2, 15)), isNotNull);
    await RamadanConfig.save(prefs, null);
    expect(RamadanConfig.read(prefs), isNull);
    await prefs.setString(ramadanCacheKey, '{broken');
    expect(RamadanConfig.read(prefs), isNull);
  });
}
