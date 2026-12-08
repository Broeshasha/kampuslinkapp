import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/push/push_registration.dart'
    show pushTokenStep, nbReminderWanted;
import 'package:kampuslink/data/push/push_test_me.dart';
import 'package:kampuslink/data/reminders/exact_plan.dart';
import 'package:kampuslink/data/reminders/nb_reminder_runner.dart';
import 'package:kampuslink/data/reminders/nb_server_reminder.dart';
import 'package:kampuslink/data/reminders/quiet_rule.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'exact_reminders_test.dart' show FakeAlarms;

/// Sunday 13 Dec 2026 [h]:[m] Algiers.
DateTime _sun(int h, [int m = 0]) => algiersToUtc(2026, 12, 13, h, m);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('the choice in the server words', () {
    test('every / tonight (first night from today) / off', () {
      expect(nbServerMode(const NbReminderPrefs(everyNight: true), '2026-12-13'), ('every', null));
      expect(
        nbServerMode(const NbReminderPrefs(tonightDays: {'2026-12-12', '2026-12-14', '2026-12-13'}), '2026-12-13'),
        ('tonight', '2026-12-13'),
      );
      expect(nbServerMode(const NbReminderPrefs(tonightDays: {'2026-12-12'}), '2026-12-13'), ('off', null));
      expect(nbServerMode(const NbReminderPrefs(), '2026-12-13'), ('off', null));
    });
  });

  group('NbServerSync (D12: saved on the server, queued offline, read back)', () {
    late List<(String, String?)> sent;
    late List<(String, String?)> applied;
    late Map<String, dynamic> server;
    var online = true;
    var signedIn = true;

    NbServerSync sync() => NbServerSync(
      prefs: prefs,
      set: () => !signedIn
          ? null
          : (mode, day) async {
              if (!online) throw Exception('offline');
              sent.add((mode, day));
              server = {'ok': true, 'mode': mode, 'day': day};
              return server;
            },
      get: () => !signedIn
          ? null
          : () async {
              if (!online) throw Exception('offline');
              return server;
            },
      now: () => _sun(18),
      applyToPhone: (mode, day) async => applied.add((mode, day)),
      backoff: (_) => const Duration(hours: 1), // the test flushes by hand
    );

    setUp(() {
      sent = [];
      applied = [];
      server = {'ok': true, 'mode': 'off', 'day': null};
      online = true;
      signedIn = true;
    });

    test('a switch change is sent at once (every, tonight, off)', () async {
      final s = sync();
      await s.changed(const NbReminderPrefs(everyNight: true));
      await s.flush();
      await s.changed(const NbReminderPrefs(tonightDays: {'2026-12-13'}));
      await s.flush();
      await s.changed(const NbReminderPrefs());
      await s.flush();
      expect(sent, [('every', null), ('tonight', '2026-12-13'), ('off', null)]);
      expect(s.pending(), isNull);
      expect(prefs.getString(nbServerLastKey), '13 18:00 off');
      s.dispose();
    });

    test('offline / no account: kept and sent later (newest choice wins)', () async {
      final s = sync();
      online = false;
      await s.changed(const NbReminderPrefs(everyNight: true));
      await s.flush();
      expect(sent, isEmpty);
      expect(s.pending()!['mode'], 'every');
      signedIn = false;
      online = true;
      await s.changed(const NbReminderPrefs(tonightDays: {'2026-12-13'}));
      await s.flush();
      expect(sent, isEmpty); // no account yet
      signedIn = true;
      await s.start(); // sign-in / start: what waited goes first
      expect(sent, [('tonight', '2026-12-13')]);
      expect(s.pending(), isNull);
      s.dispose();
    });

    test('read back at start: a new phone gets the server choice', () async {
      server = {'ok': true, 'mode': 'every', 'day': null};
      final s = sync();
      await s.start();
      expect(applied, [('every', null)]);
      expect(sent, isEmpty);
      s.dispose();
    });

    test('read back: the phone choice wins when it is on (and is sent)', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      final s = sync();
      await s.start();
      expect(applied, isEmpty);
      await s.flush();
      expect(sent, [('every', null)]);
      s.dispose();
    });

    test('same on both sides: nothing happens', () async {
      final s = sync();
      await s.start();
      expect(applied, isEmpty);
      expect(sent, isEmpty);
      s.dispose();
    });
  });

  group('server push arrives (D15: one notification)', () {
    final starts = _sun(20, 30);
    const game = 'nb-2026-12-13-se';
    final id = nbNotificationId(game);

    Future<void> planned() => writeNbPlan(prefs, [
      (gameId: game, at: _sun(20, 20), startsAt: starts),
      (gameId: 'nb-2026-12-14-se', at: algiersToUtc(2026, 12, 14, 20, 20), startsAt: algiersToUtc(2026, 12, 14, 20, 30)),
    ]);

    Map<String, dynamic> msg({bool test = false}) => {
      'kind': 'nb',
      'source': 'server',
      'day': '2026-12-13',
      if (test) 'test': '1',
    };

    test('app closed: tonight\'s own alarm is cancelled, tomorrow kept', () async {
      await planned();
      final alarms = FakeAlarms()..scheduled[id] = (at: _sun(20, 20), title: 't', body: 'b');
      final shown = await handleServerNbPush(msg(), prefs: prefs, alarms: alarms, now: _sun(20, 15));
      expect(shown, isFalse); // Android shows it itself
      expect(alarms.cancelled, [id]);
      expect(alarms.scheduled, isEmpty);
      expect(serverPushedOn(prefs, '2026-12-13'), isTrue);
      final plan = readNbPlan(prefs);
      expect(plan.firstWhere((e) => e.gameId == game).at, _sun(20, 15)); // "fired"
      expect(plan.firstWhere((e) => e.gameId != game).at, algiersToUtc(2026, 12, 14, 20, 20));
      expect(prefs.getStringList(nbPushLogKey)!.last, '13 20:15 server-2026-12-13 -> server (Android shows it)');
    });

    test('app open: the app shows it (Night Battle channel), once', () async {
      final alarms = FakeAlarms();
      final shown = await handleServerNbPush(
        msg(),
        prefs: prefs,
        alarms: alarms,
        now: _sun(20, 15),
        title: 'Night Battle at 20:30',
        body: 'It starts in 15 minutes.',
        show: true,
      );
      expect(shown, isTrue);
      expect(alarms.shown, {nbServerNotificationId('2026-12-13'): 'It starts in 15 minutes.'});
    });

    test('the kl-live topic backup that night is skipped', () async {
      await handleServerNbPush(msg(), prefs: prefs, alarms: FakeAlarms(), now: _sun(20, 15));
      await prefs.setBool(nbRemindEveryNightKey, true);
      final alarms = FakeAlarms();
      expect(
        await handleNbPush(
          {'kind': 'nb', 'game_id': game, 'starts_at': '${starts.millisecondsSinceEpoch}'},
          prefs: prefs,
          alarms: alarms,
          quiet: QuietRule.nightOnly(),
          now: _sun(20, 20),
        ),
        isFalse,
      );
      expect(alarms.shown, isEmpty);
      expect(prefs.getStringList(nbPushLogKey)!.last, endsWith('-> skip:server_push'));
    });

    test('a founder test changes nothing real', () async {
      await planned();
      final alarms = FakeAlarms();
      await handleServerNbPush(msg(test: true), prefs: prefs, alarms: alarms, now: _sun(11));
      expect(alarms.cancelled, isEmpty);
      expect(serverPushedOn(prefs, '2026-12-13'), isFalse);
    });

    test('not a server push: nothing', () async {
      final alarms = FakeAlarms();
      expect(await handleServerNbPush({'kind': 'nb', 'game_id': game}, prefs: prefs, alarms: alarms, now: _sun(20)), isFalse);
      expect(alarms.cancelled, isEmpty);
    });
  });

  test('D18: every push that arrives is written down (last 5)', () async {
    for (var i = 0; i < 6; i++) {
      await recordPushArrival(prefs, {'kind': i.isEven ? 'nb' : 'daily5', if (i == 5) 'test': '1'}, _sun(20, i), foreground: i == 4);
    }
    final log = prefs.getStringList(pushReceivedLogKey)!;
    expect(log.length, 5);
    expect(log.first, '13 20:01 daily5');
    expect(log[3], '13 20:04 nb (app open)');
    expect(log.last, '13 20:05 daily5 test');
  });

  group('D16: the push token on the server for the account', () {
    late List<String> calls;
    var token = 'tokA';

    Future<String> step({String uid = 'u1', bool? active = true}) => pushTokenStep(
      prefs: prefs,
      uid: uid,
      active: active,
      getToken: () async => token,
      register: (t) async => calls.add('register $t'),
      unregister: (t) async => calls.add('unregister $t'),
    );

    setUp(() {
      calls = [];
      token = 'tokA';
    });

    test('after sign-in: sent once; again for a new account or a refreshed token', () async {
      expect(await step(), 'sent');
      expect(await step(), 'same');
      expect(await step(uid: 'u2'), 'sent'); // another account on this phone
      token = 'tokB'; // onTokenRefresh
      expect(await step(uid: 'u2'), 'sent');
      expect(calls, ['register tokA', 'register tokA', 'register tokB']);
    });

    test('reminders off: removed; unknown: nothing', () async {
      expect(await step(active: null), 'unknown');
      expect(await step(active: false), 'off'); // never sent: nothing to remove
      await step();
      expect(await step(active: false), 'removed');
      expect(calls, ['register tokA', 'unregister tokA']);
    });

    test('a Night Battle reminder keeps the token (study reminders off)', () async {
      expect(nbReminderWanted(prefs, _sun(9)), isFalse);
      await prefs.setStringList(nbRemindTonightKey, ['2026-12-13']);
      expect(nbReminderWanted(prefs, _sun(9)), isTrue);
      expect(nbReminderWanted(prefs, algiersToUtc(2026, 12, 14, 9, 0)), isFalse); // that night is over
    });
  });

  group('D17/D18: founder server test lines', () {
    test('nb queued + why the real reminder would not go out', () {
      final lines = pushTestLines({
        'ok': true,
        'queued': true,
        'kind': 'nb',
        'this_phone': true,
        'check': {
          'kind': 'nb',
          'time': '11:00',
          'phones': 1,
          'quiet': 'school',
          'game_night': true,
          'mode': 'off',
          'remind_at': '20:15',
          'sent_tonight': false,
          'quiet_at_reminder': null,
          'would_send_tonight': false,
        },
      });
      expect(lines.first, contains('Night Battle test push to this phone'));
      expect(lines.last, contains('will NOT go out tonight: no «Remind me» saved on the server'));
    });

    test('errors and the channel kind', () {
      expect(pushTestLines({'ok': false, 'error': 'not_allowed'}).single, contains('founder only'));
      expect(pushTestLines({'ok': false, 'error': 'too_soon', 'kind': 'daily5'}).first, contains('one minute'));
      expect(pushTestLines({'ok': false, 'error': 'not_allowed', 'kind': 'channel'}).first, contains('SQL 121'));
      expect(pushTestKinds, ['nb', 'daily5', 'comeback', 'channel']);
    });
  });
}
