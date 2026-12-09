import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Founder 9 Dec: the question counter ("2/10") is always shown in a game,
/// also for short levels (it was hidden at <= 15 questions in 6de1335).
void main() {
  test('level game always shows the n/N counter', () {
    final src = File('lib/ui/fhemt/games/level_game_view.dart').readAsStringSync();
    expect(src, contains(r"Text('${i + 1}/${_s.items.length}'"));
    expect(src, isNot(contains('if (_s.items.length > 15)')));
  });
}
