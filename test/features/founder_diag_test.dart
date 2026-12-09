import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/diag/net_log.dart';
import 'package:kampuslink/features/profile/founder_diag_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kampuslink/data/push/push_registration.dart';

void main() {
  test('problemLines keeps W/E/F, newest first, capped', () {
    final recent = [
      '2026-12-08T10:00:00 I hello',
      '2026-12-08T10:00:01 W slow',
      '2026-12-08T10:00:02 E boom',
      for (var i = 0; i < 60; i++) '2026-12-08T10:01:00 E e$i',
    ];
    final p = problemLines(recent);
    expect(p.length, 50);
    expect(p.first, endsWith('e59'));
    expect(problemLines(recent.take(3).toList()), [
      '2026-12-08T10:00:02 E boom',
      '2026-12-08T10:00:01 W slow',
    ]);
  });

  test('report has every section and no query strings', () {
    final r = founderReport(
      version: '1.4.1+17',
      online: 'yes',
      probes: 'files.kampus-link.com 200 (50ms)',
      tokenSaved: 'yes (this account)',
      phone: const ['Notifications: allowed'],
      problems: const ['x E boom'],
      calls: [
        NetCall(at: DateTime(2026, 12, 8, 10), method: 'GET', host: 'a.b', path: '/p', status: 200, ms: 5),
      ],
    );
    for (final s in ['App: 1.4.1+17', 'Online: yes', 'Push token saved', 'Notifications: allowed', 'x E boom', 'GET a.b/p -> 200']) {
      expect(r, contains(s));
    }
  });

  test('report has the card swipes section (last 5 swipes)', () {
    String report(List<String> swipes) => founderReport(
      version: '1',
      online: 'yes',
      probes: '',
      tokenSaved: '',
      phone: const [],
      problems: const [],
      calls: const [],
      swipeFrames: swipes,
    );
    expect(report(const []), contains('== Card swipes (this run, last 5 swipes) =='));
    expect(report(const []), contains('none yet: swipe Reels'));
    expect(report(const ['reels 10:00:00: 20 frames']), contains('reels 10:00:00: 20 frames'));
  });

  test('pushTokenSavedFor never shows the token', () async {
    SharedPreferences.setMockInitialValues({'push_token_sent_v1': 'u1|SECRET'});
    final prefs = await SharedPreferences.getInstance();
    expect(pushTokenSavedFor(prefs, 'u1'), 'yes (this account)');
    expect(pushTokenSavedFor(prefs, 'u2'), startsWith('NO'));
    expect(pushTokenSavedFor(prefs, 'u1'), isNot(contains('SECRET')));
  });
}
