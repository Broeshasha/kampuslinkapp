import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/reminders/quiet_rule.dart';

Map<String, dynamic> _json(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final rule = QuietRule.fromJson(
    _json(quietCalendarAsset),
    _json(quietMaghribAsset),
  );

  test('Dart quiet rule == day_sim.py on every dumped case', () {
    final cases =
        _json('test/data/fixtures/quiet_rule_cases.json')['cases'] as List;
    expect(cases.length, greaterThan(2000));
    final wrong = <String>[];
    for (final c in cases.cast<Map>()) {
      final day = DateTime.parse('${c['day']}');
      final minute = c['minute'] as int;
      final reason = rule.reason(day, minute);
      final next = rule.nextAllowed(day, minute);
      if (reason != c['reason'] || next != c['next']) {
        wrong.add(
          '${c['day']} $minute: dart $reason/$next, '
          'python ${c['reason']}/${c['next']}',
        );
      }
    }
    expect(wrong, isEmpty, reason: wrong.take(10).join('\n'));
  });

  test('plain examples', () {
    // Sunday 13 Dec 2026 = school day; Tuesday ends at noon; Friday free.
    expect(rule.reason(DateTime(2026, 12, 13), 10 * 60), 'school');
    expect(rule.reason(DateTime(2026, 12, 15), 12 * 60 + 30), isNull);
    expect(rule.reason(DateTime(2026, 12, 11), 10 * 60), isNull);
    expect(rule.reason(DateTime(2026, 12, 13), 6 * 60 + 59), 'night');
    expect(rule.reason(DateTime(2026, 12, 13), 22 * 60), 'night');
    // winter break: no school rule
    expect(rule.reason(DateTime(2026, 12, 21), 10 * 60), isNull);
    final m = rule.maghrib(DateTime(2026, 12, 13))!;
    expect(rule.reason(DateTime(2026, 12, 13), m - 30), 'maghrib');
    expect(rule.reason(DateTime(2026, 12, 13), m + 30), isNull);
    expect(rule.nextAllowed(DateTime(2026, 12, 13), m), m + 30);
    expect(
      rule.nextAllowed(DateTime(2026, 12, 13), 21 * 60 + 59),
      21 * 60 + 59,
    );
    expect(rule.nextAllowed(DateTime(2026, 12, 13), 22 * 60), isNull);
  });

  test('the bundled assets load', () async {
    final loaded = await QuietRule.load();
    expect(loaded.maghrib(DateTime(2026, 12, 13)), isNotNull);
    expect(loaded.freeDay(DateTime(2026, 12, 21)), isTrue);
  });

  test('fallback without files: night + school by weekday, no Maghrib', () {
    final night = QuietRule.nightOnly();
    expect(night.reason(DateTime(2026, 12, 13), 10 * 60), 'school');
    expect(night.reason(DateTime(2026, 12, 13), 17 * 60 + 30), isNull);
    expect(night.reason(DateTime(2026, 12, 13), 23 * 60), 'night');
  });
}
