import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/features/channels/channels_suggest.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('channels suggested on 3 days, then 2 weeks of rest; never once joined', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime(2026, 12, 15, 10);
    ChannelsSuggestRule rule() => ChannelsSuggestRule(prefs, now: () => now);
    expect(rule().showToday(joinedAny: true), isFalse);
    for (var d = 0; d < 3; d++) {
      expect(rule().showToday(joinedAny: false), isTrue);
      expect(rule().showToday(joinedAny: false), isTrue); // same day again: still the same day
      now = now.add(const Duration(days: 1));
    }
    expect(rule().showToday(joinedAny: false), isFalse); // 4th day: rest starts
    now = now.add(const Duration(days: 13));
    expect(rule().showToday(joinedAny: false), isFalse);
    now = now.add(const Duration(days: 2));
    expect(rule().showToday(joinedAny: false), isTrue); // after 2 weeks: again
  });
}
