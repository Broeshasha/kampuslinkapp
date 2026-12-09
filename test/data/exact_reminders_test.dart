import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/reminders/exact_plan.dart';
import 'package:kampuslink/data/reminders/nb_alarms.dart';
import 'package:kampuslink/data/reminders/nb_reminder_runner.dart';
import 'package:kampuslink/data/reminders/quiet_rule.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _json(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

class FakeAlarms implements NbAlarms {
  final scheduled = <int, ({DateTime at, String title, String body})>{};
  final shown = <int, String>{};
  final cancelled = <int>[];

  /// Every schedule() call (ANR fix: identical runs make none).
  var scheduleCalls = 0;

  /// Notifications in the tray (the local reminder rang).
  final inTray = <int>{};

  @override
  Future<bool> isShowing(int id) async =>
      inTray.contains(id) || shown.containsKey(id);

  @override
  Future<bool?> exactAllowed() async => false;

  @override
  Future<void> schedule(
    int id,
    DateTime at,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async {
    scheduleCalls++;
    scheduled[id] = (at: at, title: title, body: body);
  }

  @override
  Future<void> showNow(
    int id,
    String title,
    String body,
    String payload, {
    required String channelName,
    required String channelDescription,
  }) async => shown[id] = body;

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    scheduled.remove(id);
  }
}

class FakeTopics implements NbTopics {
  final subs = <String>{};
  final calls = <String>[];
  bool fail = false;

  @override
  Future<void> subscribe(String topic) async {
    if (fail) throw Exception('offline');
    calls.add(topic);
    subs.add(topic);
  }

  @override
  Future<void> unsubscribe(String topic) async => subs.remove(topic);
}

/// Sunday 13 Dec 2026 [h]:[m] Algiers.
DateTime _sun(int h, [int m = 0]) => algiersToUtc(2026, 12, 13, h, m);

Map<String, Object?> _day(
  String day,
  List<String> streams, {
  bool shared = false,
}) => {
  'games': [
    for (final s in shared ? ['all'] : streams)
      {
        'id': 'nb-$day-$s',
        'streams': shared ? streams : [s],
        'shared': shared,
        'subject': 'maths',
        'starts_at': algiersToUtc(
          int.parse(day.substring(0, 4)),
          int.parse(day.substring(5, 7)),
          int.parse(day.substring(8, 10)),
          20,
          30,
        ).millisecondsSinceEpoch,
      },
  ],
};

void main() {
  final quiet = QuietRule.fromJson(
    _json(quietCalendarAsset),
    _json(quietMaghribAsset),
  );
  final schedule = _json('tools/autopilot/data/nb_schedule.json')
    ..['enabled'] = true;

  late SharedPreferences prefs;
  late FakeAlarms alarms;
  late FakeTopics topics;
  late List<String> fetched;
  late DateTime now;
  late List<(String, String)> logged;

  Future<Object?> fetch(String path) async {
    fetched.add(path);
    if (path == 'v1/nb/schedule.json') return schedule;
    final day = path.substring('v1/nb/'.length, path.length - 5);
    if (day == '2026-12-13') return _day(day, ['se', 'm', 'mtm']);
    if (day == '2026-12-14') return _day(day, ['se', 'm', 'mtm']);
    if (day == '2026-12-15') {
      return _day(day, ['se', 'm', 'mtm'], shared: true);
    }
    return null;
  }

  NbReminderRunner runner({NbFetch? f}) => NbReminderRunner(
    prefs: prefs,
    alarms: alarms,
    files: NbFiles(prefs, f ?? fetch, () => now),
    quiet: quiet,
    now: () => now,
    topics: topics,
    onScheduled: (k, at) => logged.add((k, at)),
  );

  Future<NbRunResult> run({
    bool nb = true,
    String? stream = 'se',
    bool done = false,
    NbFetch? f,
  }) =>
      runner(f: f)
          .run(nbFlag: nb, stream: stream, lang: 'en', daily5DoneToday: done);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    alarms = FakeAlarms();
    topics = FakeTopics();
    fetched = [];
    logged = [];
    now = _sun(9);
  });

  test('reminder off: nothing planned, no topics', () async {
    final r = await run();
    expect(alarms.scheduled, isEmpty);
    expect(topics.subs, isEmpty);
    expect(r.clashNight('2026-12-13'), isFalse);
  });

  test(
    'every night: 20:20 on the 3 next nights, own stream + shared, topics',
    () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      final r = await run();
      final ids = {
        nbNotificationId('nb-2026-12-13-se'),
        nbNotificationId('nb-2026-12-14-se'),
        nbNotificationId('nb-2026-12-15-all'),
      };
      expect(alarms.scheduled.keys.toSet(), ids);
      for (final s in alarms.scheduled.values) {
        expect(algiersMinute(s.at), 20 * 60 + 20);
        expect(s.title, 'Night Battle at 20:30');
      }
      expect(topics.subs, {'nb_se', 'nb_shared'});
      expect(r.clashNight('2026-12-13'), isTrue);
      expect(r.clashNight('2026-12-18'), isFalse); // Friday (rotation)
      expect(r.clashNight('2026-12-20'), isTrue); // Sunday, no file yet
      expect(logged, [for (var i = 0; i < 3; i++) ('nb', '20:20')]);
    },
  );

  test(
    'tonight only: one reminder; Daily 5 mentioned until it is done',
    () async {
      final n = NbReminderPrefs(tonightDays: {'2026-12-13'});
      await prefs.setStringList(nbRemindTonightKey, n.tonightDays.toList());
      await run();
      final id = nbNotificationId('nb-2026-12-13-se');
      expect(alarms.scheduled.keys, [id]);
      expect(alarms.scheduled[id]!.body, contains("challenge"));
      await run(done: true);
      expect(alarms.scheduled[id]!.body, isNot(contains('challenge')));
      expect(logged.length, 1); // same time: not logged again
    },
  );

  test('switch off / no stream: cancelled, topics left', () async {
    await prefs.setBool(nbRemindEveryNightKey, true);
    await run();
    expect(alarms.scheduled, isNotEmpty);
    await run(nb: false);
    expect(alarms.scheduled, isEmpty);
    expect(topics.subs, isEmpty);
    expect(readNbPlan(prefs), isEmpty);
    await run(stream: null);
    expect(alarms.scheduled, isEmpty);
  });

  test('schedule switched off on the CDN: no reminder, no clash', () async {
    await prefs.setBool(nbRemindEveryNightKey, true);
    schedule['enabled'] = false;
    final r = await run();
    schedule['enabled'] = true;
    expect(alarms.scheduled, isEmpty);
    expect(r.clashNight('2026-12-13'), isFalse);
  });

  test('a fired reminder is never cancelled (stays in the tray)', () async {
    await prefs.setBool(nbRemindEveryNightKey, true);
    await run();
    now = _sun(20, 22);
    alarms.cancelled.clear();
    await run();
    expect(
      alarms.cancelled,
      isNot(contains(nbNotificationId('nb-2026-12-13-se'))),
    );
    expect(
      readNbPlan(prefs).map((e) => e.gameId),
      contains('nb-2026-12-13-se'),
    );
  });

  test('offline: the copy on the phone is used', () async {
    await prefs.setBool(nbRemindEveryNightKey, true);
    await run();
    final before = Map.of(alarms.scheduled);
    now = now.add(const Duration(hours: 4)); // copy too old -> refetch fails
    alarms.cancelled.clear();
    final r = await run(f: (_) async => throw const SocketException('off'));
    // the plan from the copy is the same: the reminders stay as they are
    expect(alarms.scheduled, before);
    expect(alarms.scheduled, isNotEmpty);
    expect(alarms.cancelled, isEmpty);
    expect(readNbPlan(prefs), hasLength(before.length));
    expect(r.clashNight('2026-12-14'), isTrue);
  });

  group('ANR fix: only what changed reaches the plugin', () {
    test('second identical run = 0 cancel, 0 schedule', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      await run();
      expect(alarms.scheduleCalls, 3);
      alarms.scheduleCalls = 0;
      alarms.cancelled.clear();
      await run();
      await run();
      expect(alarms.scheduleCalls, 0);
      expect(alarms.cancelled, isEmpty);
      expect(alarms.scheduled, hasLength(3));
    });

    test('Daily 5 done (one text changes): only tonight is scheduled again, '
        'nothing cancelled', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      await run();
      alarms.scheduleCalls = 0;
      alarms.cancelled.clear();
      await run(done: true);
      expect(alarms.scheduleCalls, 1);
      expect(alarms.cancelled, isEmpty);
      final id = nbNotificationId('nb-2026-12-13-se');
      expect(alarms.scheduled[id]!.body, isNot(contains('challenge')));
    });

    test('one night turned off: 1 cancel, 0 schedule', () async {
      final n = NbReminderPrefs(tonightDays: {'2026-12-13', '2026-12-14'});
      await prefs.setStringList(nbRemindTonightKey, n.tonightDays.toList());
      await run();
      expect(alarms.scheduled, hasLength(2));
      alarms.scheduleCalls = 0;
      alarms.cancelled.clear();
      await prefs.setStringList(nbRemindTonightKey, ['2026-12-13']);
      await run();
      expect(alarms.scheduleCalls, 0);
      expect(alarms.cancelled, [nbNotificationId('nb-2026-12-14-se')]);
    });

    test('first run after the update (no texts record): scheduled once, '
        'then quiet', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      await run();
      await prefs.remove(nbLocalSigKey); // as written by build 16
      alarms.scheduleCalls = 0;
      await run();
      expect(alarms.scheduleCalls, 3);
      alarms.scheduleCalls = 0;
      await run();
      expect(alarms.scheduleCalls, 0);
    });
  });

  group('FCM backup (no double alert)', () {
    final starts = _sun(20, 30);
    Map<String, dynamic> msg([String id = 'nb-2026-12-13-se']) => {
      'kind': 'nb',
      'game_id': id,
      'starts_at': '${starts.millisecondsSinceEpoch}',
    };

    Future<bool> push({DateTime? at, String id = 'nb-2026-12-13-se'}) =>
        handleNbPush(
          msg(id),
          prefs: prefs,
          alarms: alarms,
          quiet: quiet,
          now: at ?? _sun(20, 20),
        );

    setUp(() async {
      await writeExactContext(prefs, (
        nb: true,
        exact: false,
        stream: 'se',
        lang: 'fr',
      ));
      await prefs.setBool(nbRemindEveryNightKey, true);
    });

    test('local reminder rang (in the tray): the push shows nothing', () async {
      await run();
      final id = nbNotificationId('nb-2026-12-13-se');
      alarms.inTray.add(id);
      expect(await push(), isFalse);
      expect(alarms.shown, isEmpty);
      expect(
        prefs.getStringList(nbPushLogKey)!.single,
        endsWith('-> skip:local_in_tray'),
      );
    });

    test('local reminder planned but held by the phone: the push shows it and '
        'cancels the late local one (fix 5 Dec)', () async {
      await run();
      final id = nbNotificationId('nb-2026-12-13-se');
      expect(alarms.scheduled.keys, contains(id));
      expect(await push(), isTrue);
      expect(alarms.shown.keys, [id]);
      expect(alarms.scheduled.keys, isNot(contains(id))); // cancelled
      expect(
        readNbPlan(prefs).where((e) => e.gameId == 'nb-2026-12-13-se').length,
        1,
      );
      // the app's next run does not plan it again
      alarms.cancelled.clear();
      now = _sun(20, 21);
      await run();
      expect(alarms.scheduled.keys, isNot(contains(id)));
      expect(
        prefs.getStringList(nbPushLogKey)!.single,
        '13 20:20 nb-2026-12-13-se -> shown',
      );
    });

    test('no local reminder (app not opened): shown once, same id', () async {
      expect(await push(), isTrue);
      expect(alarms.shown.keys, [nbNotificationId('nb-2026-12-13-se')]);
      expect(alarms.shown.values.single, contains('défi du jour'));
      expect(await push(), isFalse); // a second copy
      expect(prefs.getStringList(firedInboxKey), ['nb_push']);
    });

    test('reminder off, switch off, wrong kind, quiet time: nothing', () async {
      await prefs.setBool(nbRemindEveryNightKey, false);
      expect(await push(), isFalse);
      await prefs.setBool(nbRemindEveryNightKey, true);
      await writeExactContext(prefs, (
        nb: false,
        exact: false,
        stream: 'se',
        lang: 'fr',
      ));
      expect(await push(), isFalse);
      await writeExactContext(prefs, (
        nb: true,
        exact: false,
        stream: 'se',
        lang: 'fr',
      ));
      expect(
        await handleNbPush(
          {'kind': 'daily5'},
          prefs: prefs,
          alarms: alarms,
          quiet: quiet,
          now: _sun(20, 20),
        ),
        isFalse,
      );
      expect(await push(at: _sun(22, 5)), isFalse); // night
      expect(alarms.shown, isEmpty);
    });

    test('Daily 5 done today: the text does not mention it', () async {
      await prefs.setString(
        'daily5_progress',
        jsonEncode({
          'day': '2026-12-13',
          'done': true,
          'answers': [],
          'score': 5,
        }),
      );
      expect(await push(), isTrue);
      expect(alarms.shown.values.single, isNot(contains('défi')));
    });
  });

  group('FCM topics', () {
    test('subscribed again once a day even if the record says done', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      await run();
      expect(topics.calls, ['nb_se', 'nb_shared']);
      await run();
      expect(topics.calls.length, 2); // same day: nothing new
      now = now.add(const Duration(days: 1));
      await run();
      expect(topics.calls.length, 4); // new day: both again (idempotent)
    });

    test('a failed subscribe is not recorded: tried again next run', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      topics.fail = true;
      await run();
      expect(prefs.getStringList(nbTopicsKey), isEmpty);
      expect(prefs.getString(nbTopicsDayKey), isNull);
      topics.fail = false;
      await run();
      expect(prefs.getStringList(nbTopicsKey), ['nb_se', 'nb_shared']);
      expect(prefs.getString(nbTopicsDayKey), '2026-12-13');
    });

    test('topic names match kl-live (nb_<stream>, nb_shared)', () async {
      await prefs.setBool(nbRemindEveryNightKey, true);
      await run(stream: 'mtm');
      expect(topics.subs, {'nb_mtm', 'nb_shared'});
    });
  });

  test('SQL 129: the server reminder of tonight arrived -> no local alarm '
      'tonight (planned again from tomorrow)', () async {
    await prefs.setBool(nbRemindEveryNightKey, true);
    await prefs.setString('nb_server_push_day_v1', '2026-12-13');
    await run();
    expect(
      alarms.scheduled.keys,
      isNot(contains(nbNotificationId('nb-2026-12-13-se'))),
    );
    expect(
      alarms.scheduled.keys,
      contains(nbNotificationId('nb-2026-12-14-se')),
    );
  });

  test('context round trip', () async {
    await writeExactContext(prefs, (
      nb: true,
      exact: true,
      stream: 'mtm',
      lang: 'ar',
    ));
    expect(readExactContext(prefs), (
      nb: true,
      exact: true,
      stream: 'mtm',
      lang: 'ar',
    ));
  });
}
