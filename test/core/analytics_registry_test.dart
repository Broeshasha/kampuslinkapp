import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/analytics/analytics.dart';

/// Phone session 8 Dec: 'play_quick_match' and 'home_item' were logged but
/// not registered (assert in debug, dropped in release). Every
/// `Analytics.log('<name>'` in lib/ must be in [Analytics.events].
void main() {
  test('every Analytics.log name in lib/ is registered', () {
    final call = RegExp(r"Analytics\.log\(\s*'([^']+)'");
    final nonLiteral = RegExp(r"Analytics\.log\(\s*[^'\s]");
    final missing = <String>[];
    final dynamicNames = <String>[];
    var found = 0;
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      for (final m in call.allMatches(text)) {
        found++;
        final name = m.group(1)!;
        if (!Analytics.events.contains(name)) missing.add('$name (${f.path})');
      }
      if (nonLiteral.hasMatch(text)) dynamicNames.add(f.path);
    }
    expect(found, greaterThan(20), reason: 'the scan finds the calls');
    expect(missing, isEmpty, reason: 'add them to Analytics.events');
    expect(
      dynamicNames,
      isEmpty,
      reason: 'use a literal event name so this test can check it',
    );
  });
}
