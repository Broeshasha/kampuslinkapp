import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/god/god_values.dart';

void main() {
  group('the "<10" rule and numbers', () {
    test('a small group stays "<10", never a number', () {
      expect(countText('<10'), '<10');
      expect(countValue('<10'), isNull);
      expect(countText(0), '0');
      expect(countText(12), '12');
      expect(countText(1234567), '1 234 567');
      expect(countText(null), '—');
    });

    test('percent only when the server sent one', () {
      expect(pctText(50.0), '50%');
      expect(pctText(29.4), '29.4%');
      expect(pctText(null), '—');
      expect(pctText('<10'), '—');
    });

    test('a sum with a "<10" day is a lower bound', () {
      expect(sumText([10, 12, null]), '22');
      expect(sumText([10, '<10', 3]), '14+'); // a "<10" day is at least 1
      expect(sumText(['<10', '<10']), '2+');
      expect(sumText(const []), '0');
    });

    test('trend arrows', () {
      expect(trendOf(1), Trend.up);
      expect(trendOf(-1), Trend.down);
      expect(trendOf(0), Trend.same);
      expect(trendOf(null), Trend.none);
    });

    test('build names', () {
      expect(buildName('21'), '1.4.1+21');
      expect(buildName('13'), '1.4.0 (13)');
    });
  });

  group('saved days', () {
    final g = GodDays.fromJson({
      'ok': true,
      'today': '2026-12-21',
      'days': [
        {'day': '2026-12-19', 'computed_at': '2026-12-20T03:00:00Z', 'data': {'signups': 12, 'active': '<10'}},
        {
          'day': '2026-12-20',
          'computed_at': '2026-12-21T03:00:00Z',
          'data': {'signups': '<10', 'active': 30, 'snapshot': {'retention': []}},
        },
      ],
      'manual': {'play_installs:2026-12-14': 120, 'play_installs:2026-12-07': 80, 'play_rollout': 20},
      'audit': [
        {'at': '2026-12-21T10:00:00Z', 'key': 'home_ranker', 'old': 'off', 'new': 'on'},
      ],
    });

    test('newest first, series oldest first', () {
      expect(g.days.first.day, DateTime.utc(2026, 12, 20));
      final s = g.series((d) => d['signups']);
      expect(s.map((p) => p.v).toList(), [12, '<10']);
      expect(g.latestSnapshot?.day, DateTime.utc(2026, 12, 20));
    });

    test('Play installs per week, newest first', () {
      expect(g.playInstalls.map((e) => e.n).toList(), [120, 80]);
      expect(g.audit.single['key'], 'home_ranker');
    });

    test('Monday of a week', () {
      expect(mondayOf(DateTime.utc(2026, 12, 21)), DateTime.utc(2026, 12, 21));
      expect(mondayOf(DateTime.utc(2026, 12, 27)), DateTime.utc(2026, 12, 21));
    });
  });

  group('switch confirm', () {
    test('a dangerous switch needs exactly YES', () {
      expect(canConfirmSwitch(danger: true, typed: '', from: 'off', to: 'on'), isFalse);
      expect(canConfirmSwitch(danger: true, typed: 'yes', from: 'off', to: 'on'), isFalse);
      expect(canConfirmSwitch(danger: true, typed: 'Y', from: 'off', to: 'on'), isFalse);
      expect(canConfirmSwitch(danger: true, typed: 'YES', from: 'off', to: 'on'), isTrue);
      expect(canConfirmSwitch(danger: true, typed: ' YES ', from: 'off', to: 'on'), isTrue);
    });

    test('no value, or the same value, cannot be confirmed', () {
      expect(canConfirmSwitch(danger: false, typed: '', from: 'off', to: null), isFalse);
      expect(canConfirmSwitch(danger: false, typed: '', from: 'off', to: 'off'), isFalse);
      expect(canConfirmSwitch(danger: false, typed: '', from: 'off', to: 'on'), isTrue);
    });

    test('the dangerous list and the whitelist (no videos, no auto)', () {
      expect(dangerSwitches, {'content_v2_percent', 'brain_mode', 'notif_v2_mode'});
      expect(knownSwitches, isNot(contains('videos')));
      for (final k in knownSwitches) {
        expect(switchTexts[k], isNotNull, reason: k);
        expect(switchTexts[k]!.back, isNotEmpty, reason: k);
      }
      expect(switchTexts['notif_v2_mode']!.happens('off'), contains('EMERGENCY OFF'));
    });
  });

  group('system health', () {
    final now = DateTime.utc(2026, 12, 21, 15); // 16:00 Algiers
    Map<String, dynamic> sys({int mb = 100, String? brainRun, String mode = 'testers'}) => {
      'db_bytes': mb * 1024 * 1024,
      'brain_mode': mode,
      'brain_last_run': brainRun,
      'god_last_day': '2026-12-21',
      'alerts': const [],
      'notif_today': {'sent': 100, 'failed': 1},
    };
    final good = CdnFacts(
      heartbeatAt: now.subtract(const Duration(minutes: 20)),
      check: const {'day': '2026-12-21', 'ok': true, 'streams': ['se', 'm']},
      daily5Indexes: {
        'se': {'days': {'2027-02-10': 1}},
        'm': {'days': {'2027-02-09': 1}},
      },
      nbIndex: const {'days': ['2027-01-20']},
      telegram: const {'days': {'2026-12-21': {'poll': true}}},
    );
    Level lv(List<GodCheck> c, String k) => c.firstWhere((x) => x.key == k).level;

    test('all fine = green (R2 / Modal are honest grey)', () {
      final c = systemChecks(sys(brainRun: '2026-12-21T02:15:00Z'), good, now);
      expect(worst(c.map((x) => x.level)), Level.green);
      expect(lv(c, 'r2'), Level.grey);
      expect(lv(c, 'daily5'), Level.green);
      expect(c.where((x) => x.level == Level.green).every((x) => x.todo.isEmpty), isTrue);
    });

    test('a stopped kl-push is red with what to do', () {
      final c = systemChecks(sys(), CdnFacts(heartbeatAt: now.subtract(const Duration(hours: 5))), now);
      final hb = c.firstWhere((x) => x.key == 'heartbeat');
      expect(hb.level, Level.red);
      expect(hb.todo, contains('kl-push'));
      expect(worst(c.map((x) => x.level)), Level.red);
    });

    test('database near 500 MB', () {
      expect(lv(systemChecks(sys(mb: 400), good, now), 'db'), Level.amber);
      expect(lv(systemChecks(sys(mb: 470), good, now), 'db'), Level.red);
    });

    test('Daily 5 horizon = the earliest stream end', () {
      expect(daily5Horizon(good.daily5Indexes), DateTime.utc(2027, 2, 9));
      expect(daily5Horizon({'se': null}), isNull);
    });

    test('offline: CDN checks are grey, never red', () {
      final c = systemChecks(sys(), const CdnFacts(readOk: false), now);
      expect(lv(c, 'heartbeat'), Level.grey);
      expect(c.any((x) => x.key == 'daily5'), isFalse);
    });

    test('brain off is grey; undo is amber', () {
      expect(lv(systemChecks(sys(mode: 'off'), good, now), 'brain'), Level.grey);
      final s = sys(brainRun: '2026-12-21T02:15:00Z')..['brain_undo'] = 1;
      expect(lv(systemChecks(s, good, now), 'brain'), Level.amber);
    });
  });
}
