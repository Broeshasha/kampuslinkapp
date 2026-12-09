import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/reminders/exact_plan.dart';
import 'package:kampuslink/data/reminders/quiet_rule.dart';
import 'package:kampuslink/data/reminders/ramadan.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';

Map<String, dynamic> _json(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

/// Algiers wall time -> UTC.
DateTime _at(int y, int mo, int d, int h, int mi) =>
    algiersToUtc(y, mo, d, h, mi);

String _hm(DateTime t) {
  final w = algiersWall(t);
  return '${w.hour.toString().padLeft(2, '0')}:${w.minute.toString().padLeft(2, '0')}';
}

void main() {
  final quiet = QuietRule.fromJson(
    _json(quietCalendarAsset),
    _json(quietMaghribAsset),
  );
  bool noNb(String _) => false;

  group('Daily 5 reminder (exact)', () {
    // Sunday 13 Dec 2026, a school day; Maghrib 17:3x -> window ends ~18:0x.
    final morning = _at(2026, 12, 13, 9, 0);

    test('slot times outside quiet time stay exact', () {
      final plan = [_at(2026, 12, 13, 18, 30), _at(2026, 12, 13, 21, 30)];
      final out = adjustDaily5Plan(
        plan,
        quiet: quiet,
        now: morning,
        daily5DoneToday: false,
        nbNight: noNb,
      );
      expect(out.map(_hm), ['18:30', '21:30']);
    });

    test(
      'a slot inside the Maghrib window moves to the first allowed minute',
      () {
        // Ramadan day 15 Feb 2027 (day_sim test: after_school moves)
        final day = DateTime(2027, 2, 15);
        final m = quiet.maghrib(day)!;
        expect(quiet.reason(day, 18 * 60 + 30), 'maghrib');
        final out = adjustDaily5Plan(
          [_at(2027, 2, 15, 18, 30)],
          quiet: quiet,
          now: _at(2027, 2, 15, 9, 0),
          daily5DoneToday: false,
          nbNight: noNb,
        );
        expect(algiersMinute(out.single), m + 30);
      },
    );

    test('in school hours: moved to 17:00 (Sun) / 12:00 (Tue)', () {
      final out = adjustDaily5Plan(
        [_at(2026, 12, 13, 10, 0), _at(2026, 12, 15, 10, 0)],
        quiet: quiet,
        now: morning.subtract(const Duration(hours: 3)),
        daily5DoneToday: false,
        nbNight: noNb,
      );
      expect(out.map(_hm), ['17:00', '12:00']);
    });

    test('nothing allowed before 22:00: skipped', () {
      final out = adjustDaily5Plan(
        [_at(2026, 12, 13, 22, 15)],
        quiet: quiet,
        now: morning,
        daily5DoneToday: false,
        nbNight: noNb,
      );
      expect(out, isEmpty);
    });

    test(
      "today's Daily 5 done: today's reminder cancelled, tomorrow's kept",
      () {
        final out = adjustDaily5Plan(
          [_at(2026, 12, 13, 20, 30), _at(2026, 12, 14, 20, 30)],
          quiet: quiet,
          now: morning,
          daily5DoneToday: true,
          nbNight: noNb,
        );
        expect(out, [_at(2026, 12, 14, 20, 30)]);
      },
    );

    test(
      '20:30 clash: skipped on Night Battle nights with the NB reminder on',
      () {
        final out = adjustDaily5Plan(
          [
            _at(2026, 12, 13, 20, 30),
            _at(2026, 12, 14, 20, 30),
            _at(2026, 12, 15, 20, 30),
          ],
          quiet: quiet,
          now: morning,
          daily5DoneToday: false,
          nbNight: (day) => day == '2026-12-13' || day == '2026-12-15',
        );
        expect(out, [_at(2026, 12, 14, 20, 30)]);
      },
    );

    test('no clash for the 18:30 and 21:30 slots on a Night Battle night', () {
      final out = adjustDaily5Plan(
        [_at(2026, 12, 13, 18, 30), _at(2026, 12, 14, 21, 30)],
        quiet: quiet,
        now: morning,
        daily5DoneToday: false,
        nbNight: (_) => true,
      );
      expect(out.length, 2);
    });

    test('past times are dropped', () {
      final out = adjustDaily5Plan(
        [_at(2026, 12, 13, 18, 30)],
        quiet: quiet,
        now: _at(2026, 12, 13, 19, 0),
        daily5DoneToday: false,
        nbNight: noNb,
      );
      expect(out, isEmpty);
    });
  });

  group('Ramadan (app_config ramadan, SQL 121)', () {
    final ramadan = quiet.withRamadan(
      RamadanConfig.fromJson(_json('tools/autopilot/data/ramadan.json')),
    );
    // Monday 15 Feb 2027 = Ramadan (estimate 8 Feb - 9 Mar)
    final morning = _at(2027, 2, 15, 9, 0);

    test(
      'slot times ring later: 18:30 -> 21:15, 20:30 -> 22:15, 21:30 -> 22:45',
      () {
        final out = adjustDaily5Plan(
          [
            _at(2027, 2, 15, 18, 30),
            _at(2027, 2, 16, 20, 30),
            _at(2027, 2, 17, 21, 30),
          ],
          quiet: ramadan,
          now: morning,
          daily5DoneToday: false,
          nbNight: noNb,
        );
        expect(out.map(_hm), ['21:15', '22:15', '22:45']);
      },
    );

    test(
      'an own time stays; inside iftar it moves after it; 23:30 is night',
      () {
        final m = ramadan.maghrib(DateTime(2027, 2, 15))!;
        final iftar = _at(2027, 2, 15, m ~/ 60, m % 60);
        final out = adjustDaily5Plan(
          [_at(2027, 2, 15, 19, 45), iftar, _at(2027, 2, 16, 23, 40)],
          quiet: ramadan,
          now: morning,
          daily5DoneToday: false,
          nbNight: noNb,
        );
        expect(out, [
          _at(2027, 2, 15, 19, 45),
          iftar.add(const Duration(minutes: 30)),
        ]);
      },
    );

    test("today's slot passed at 18:30 still rings at 21:15 (todaySlot)", () {
      final out = adjustDaily5Plan(
        const [],
        quiet: ramadan,
        now: _at(2027, 2, 15, 19, 0),
        daily5DoneToday: false,
        nbNight: noNb,
        todaySlot: _at(2027, 2, 15, 18, 30),
      );
      expect(out, [_at(2027, 2, 15, 21, 15)]);
      // outside Ramadan the passed time stays passed
      expect(
        adjustDaily5Plan(
          const [],
          quiet: quiet,
          now: _at(2026, 12, 13, 19, 0),
          daily5DoneToday: false,
          nbNight: noNb,
          todaySlot: _at(2026, 12, 13, 18, 30),
        ),
        isEmpty,
      );
    });

    test('Night Battle clash uses the Ramadan start 21:45', () {
      final ramadanNb = quiet.withRamadan(
        RamadanConfig.fromJson({
          ..._json('tools/autopilot/data/ramadan.json'),
          'daily5_slots': {'after_school': '21:40'},
        }),
      );
      final out = adjustDaily5Plan(
        [_at(2027, 2, 15, 18, 30), _at(2026, 12, 14, 20, 30)],
        quiet: ramadanNb,
        now: _at(2026, 12, 14, 9, 0),
        daily5DoneToday: false,
        nbNight: (_) => true,
      );
      // 21:40 is 5 min before 21:45 -> skipped; 20:30 on a normal NB night -> skipped too
      expect(out, isEmpty);
    });

    test('Night Battle reminder 21:35 from a 21:45 game (day file time)', () {
      final game = NbGame(
        id: 'nb-2027-02-15-se',
        streams: const ['se'],
        startsAt: _at(2027, 2, 15, 21, 45),
      );
      final at = planNbReminder(
        game,
        quiet: ramadan,
        minutesBefore: 10,
        now: morning,
      );
      expect(_hm(at!), '21:35');
    });
  });

  group('Night Battle reminder', () {
    final game = NbGame(
      id: 'nb-2026-12-13-se',
      streams: const ['se'],
      startsAt: _at(2026, 12, 13, 20, 30),
    );

    test('20:20 (10 minutes before)', () {
      final at = planNbReminder(
        game,
        quiet: quiet,
        minutesBefore: 10,
        now: _at(2026, 12, 13, 9, 0),
      );
      expect(_hm(at!), '20:20');
    });

    test('quiet until after the start (summer Maghrib): no reminder', () {
      // 20 Jun 2027: Maghrib ~20:1x -> quiet until ~20:4x, after the start
      final summer = NbGame(
        id: 'nb-2027-06-20-se',
        streams: const ['se'],
        startsAt: _at(2027, 6, 20, 20, 30),
      );
      expect(quiet.reason(DateTime(2027, 6, 20), 20 * 60 + 20), 'maghrib');
      expect(
        planNbReminder(
          summer,
          quiet: quiet,
          minutesBefore: 10,
          now: _at(2027, 6, 20, 9, 0),
        ),
        isNull,
      );
    });

    test('already past: none', () {
      expect(
        planNbReminder(
          game,
          quiet: quiet,
          minutesBefore: 10,
          now: _at(2026, 12, 13, 20, 25),
        ),
        isNull,
      );
    });

    test('stream filter + day file parsing', () {
      final games = NbGame.listFromDayFile({
        'games': [
          {
            'id': 'nb-d-se',
            'streams': ['se'],
            'subject': 'maths',
            'starts_at': 1,
          },
          {
            'id': 'nb-d-all',
            'streams': ['se', 'm', 'mtm'],
            'shared': true,
            'starts_at': 1,
          },
          {'id': 'broken'},
        ],
      });
      expect(games.length, 2);
      expect(games.where((g) => g.forStream('m')).map((g) => g.id), [
        'nb-d-all',
      ]);
      expect(games.where((g) => g.forStream('se')).length, 2);
    });

    test('schedule.json: switch, start, rotation, off days', () {
      final s = NbScheduleInfo.fromJson(
        _json('tools/autopilot/data/nb_schedule.json')
          ..['enabled'] = true
          ..['off_days'] = ['2026-12-14'],
      );
      expect(s.startMinute, 20 * 60 + 30);
      expect(s.reminderMinutesBefore, 10);
      expect(s.gameNight('2026-12-13'), isTrue); // Sunday
      expect(s.gameNight('2026-12-11'), isFalse); // Friday
      expect(s.gameNight('2026-12-14'), isFalse); // off day
      expect(
        NbScheduleInfo.fromJson(const {'enabled': false})
            .gameNight('2026-12-13'),
        isFalse,
      );
    });
  });

  group('no double alert', () {
    test('local reminder and FCM backup share one id per game', () {
      final a = nbNotificationId('nb-2026-12-13-se');
      expect(a, nbNotificationId('nb-2026-12-13-se'));
      expect(a, inInclusiveRange(nbFirstId, nbFirstId + nbIdSpan - 1));
      expect(a == nbNotificationId('nb-2026-12-13-m'), isFalse);
    });

    final starts = _at(2026, 12, 13, 20, 30);
    final now = _at(2026, 12, 13, 20, 20);
    bool show({
      Set<String> planned = const {},
      bool on = true,
      String? quietReason,
      DateTime? at,
    }) => shouldShowNbPush(
      gameId: 'g1',
      startsAt: starts,
      now: at ?? now,
      alreadyShown: planned,
      remindOn: on,
      quietReason: quietReason,
    );

    test('shown unless the student already has one for that game', () {
      expect(show(), isTrue);
      expect(show(planned: {'g1'}), isFalse);
      expect(show(planned: {'other'}), isTrue);
    });

    test('not shown when off, in quiet time or long after the start', () {
      expect(show(on: false), isFalse);
      expect(show(quietReason: 'maghrib'), isFalse);
      expect(show(at: starts.add(const Duration(minutes: 6))), isFalse);
    });

    test('nb payloads are not study reminders', () {
      expect(isNbPayload('nb:g1'), isTrue);
      expect(isNbPayload('2026-12-13T19:30:00.000Z'), isFalse);
      expect(isNbPayload(null), isFalse);
    });
  });
}
