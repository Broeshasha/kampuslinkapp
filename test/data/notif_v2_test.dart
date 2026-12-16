import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/pending_link.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart';
import 'package:kampuslink/data/notif_v2/notif_prefs.dart';
import 'package:kampuslink/data/notif_v2/notif_push.dart';
import 'package:kampuslink/features/notif_v2/notif_ask.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notifications V2, app side (docs/claude/NOTIF_V2_APP.md).

class FakePlatform implements NotifPlatform {
  final log = <String>[];
  bool? allowed = true;
  List<String> blocked = const [];

  @override
  Future<void> createChannel(NotifChannelDef c, String lang) async =>
      log.add('create ${c.id} ${c.high ? 'high' : 'default'} ${c.name(lang)}');
  @override
  Future<void> deleteChannel(String id) async => log.add('delete $id');
  @override
  Future<void> cancelAllLocal() async => log.add('cancelAllLocal');
  @override
  Future<void> cancelAllJobs() async => log.add('cancelAllJobs');
  @override
  Future<bool?> notificationsAllowed() async => allowed;
  @override
  Future<List<String>> blockedChannels() async => blocked;
}

class FakeApi implements NotifApi {
  final calls = <String>[];
  final sentEvents = <Map<String, dynamic>>[];
  final patches = <Map<String, dynamic>>[];
  bool offline = false;
  final pauseIso = DateTime.now().add(const Duration(days: 7)).toUtc().toIso8601String();
  late Map<String, dynamic> server = {
    'ok': true, 'study': true, 'channels': true, 'nb': true, 'challenges': true,
    'announcements': true, 'paused': false, 'paused_until': null, 'study_time': null,
  };

  void _net() {
    if (offline) throw const SocketException('offline');
  }

  @override
  Future<Map<String, dynamic>> registerToken({
    required String token,
    required String lang,
    required bool? perm,
    required List<String> blocked,
    int? build,
  }) async {
    _net();
    calls.add('register $lang $perm ${blocked.join(',')} $build');
    return {'ok': true};
  }

  @override
  Future<Map<String, dynamic>> getPrefs() async {
    _net();
    calls.add('get');
    return server;
  }

  @override
  Future<Map<String, dynamic>> setPrefs(Map<String, dynamic> patch) async {
    _net();
    patches.add(patch);
    for (final e in patch.entries) {
      if (e.key == 'pause_week') {
        server['paused'] = e.value;
        server['paused_until'] = e.value == true ? pauseIso : null;
      } else {
        server[e.key] = e.value;
      }
    }
    return server;
  }

  @override
  Future<Map<String, dynamic>> events(List<Map<String, dynamic>> events) async {
    _net();
    sentEvents.addAll(events);
    return {'ok': true, 'n': events.length};
  }
}

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('channels', () {
    test('the 5 ids are exactly kl-push fcm.js KIND_CHANNEL', () {
      final fcm = File('backend/workers/kl-push/fcm.js').readAsStringSync();
      final m = RegExp(r'const KIND_CHANNEL = \{([^}]*)\}').firstMatch(fcm)!;
      final ids = RegExp(r"'([a-z0-9_]+_v3)'").allMatches(m.group(1)!).map((e) => e.group(1)).toSet();
      expect(ids, {for (final c in notifChannels) c.id});
      expect(fcm, contains("sound: 'fhemt_chime'"));
      expect(notifSound, 'fhemt_chime');
      expect(File('android/app/src/main/res/raw/fhemt_chime.wav').existsSync(), isTrue);
      expect(File('android/app/src/main/res/raw/keep_kampuslink.xml').readAsStringSync(), contains('@raw/fhemt_chime'));
      expect(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('android:value="study_v3"'),
      );
    });

    test('created in the app language, importance per design 11', () async {
      final p = FakePlatform();
      await createNotifChannels(p, 'fr');
      expect(p.log, [
        "create study_v3 default Rappels d'étude",
        'create channels_v3 default Questions des chaînes',
        'create night_battle_v3 high Night Battle',
        'create challenges_v3 high Résultats des défis',
        'create announcements_v3 default Annonces de Fhemt',
      ]);
      p.log.clear();
      await createNotifChannels(p, 'ar');
      expect(p.log.first, 'create study_v3 default تذكير المراجعة');
      expect({for (final c in notifChannels) c.pref}, NotifPrefs.switches.toSet()); // 1:1
    });

    test('current language: the choice, else the phone, else French', () {
      expect(currentNotifLang(const Locale('ar'), const [Locale('en')]), 'ar');
      expect(currentNotifLang(null, const [Locale('de'), Locale('en')]), 'en');
      expect(currentNotifLang(null, const [Locale('de')]), 'fr');
    });
  });

  group('migration', () {
    test('runs once: cancels all, jobs, deletes ONLY the listed old channels, then channels at every start', () async {
      final p = FakePlatform();
      await notifStartup(prefs, p, 'en');
      expect(p.log.take(6), [
        'cancelAllLocal',
        'cancelAllJobs',
        'delete study_reminders',
        'delete night_battle',
        'delete night_battle_v2',
        'delete kampuslink_news',
      ]);
      expect(p.log.where((l) => l.startsWith('create')), hasLength(5));
      p.log.clear();
      await notifStartup(prefs, p, 'en'); // second start
      expect(p.log.where((l) => !l.startsWith('create')), isEmpty);
      expect(p.log, hasLength(5));
    });

    test('old Night Battle topics dropped once; a hanging call retries next start', () async {
      prefs.setStringList('nb_topics_v1', ['nb_se', 'nb_shared']);
      final left = <String>[];
      await dropOldNbTopics(prefs, (t) async => left.add(t));
      expect(left.toSet(), {'nb_shared', 'nb_se', 'nb_m', 'nb_mtm'});
      expect(prefs.getStringList('nb_topics_v1'), isNull);
      left.clear();
      await dropOldNbTopics(prefs, (t) async => left.add(t));
      expect(left, isEmpty);
    });
  });

  group('token', () {
    Future<String> step(FakeApi api, {String lang = 'ar', bool? perm = true, DateTime? now, String token = 'tok'}) =>
        notifTokenStep(
          prefs: prefs,
          uid: 'u1',
          getToken: () async => token,
          lang: lang,
          perm: perm,
          blocked: const [],
          build: 17,
          now: now ?? DateTime.utc(2026, 12, 15, 10),
          api: api,
        );

    test('sent with notif_perm also when OFF; again only on a change or a new day', () async {
      final api = FakeApi();
      expect(await step(api, perm: false), 'sent');
      expect(api.calls.single, 'register ar false  17');
      expect(await step(api, perm: false), 'same');
      expect(await step(api, perm: true), 'sent'); // permission change
      expect(await step(api, perm: true, lang: 'fr'), 'sent'); // language change
      expect(await step(api, perm: true, lang: 'fr', token: 'new'), 'sent'); // token refresh
      expect(await step(api, perm: true, lang: 'fr', token: 'new'), 'same');
      expect(await step(api, perm: true, lang: 'fr', token: 'new', now: DateTime.utc(2026, 12, 16, 10)), 'sent');
      expect(prefs.getString(notifTokenMarkKey), isNot(contains('new'))); // never the token itself
    });

    test('offline: nothing saved, sent at the next trigger', () async {
      final api = FakeApi()..offline = true;
      await expectLater(step(api), throwsA(isA<SocketException>()));
      expect(prefs.getString(notifTokenMarkKey), isNull);
      api.offline = false;
      expect(await step(api), 'sent');
    });
  });

  group('tap routing', () {
    test('route from a v3 push, old kinds, refused routes', () {
      expect(notifRouteFrom({'v': '3', 'route': '/daily5'}), '/daily5');
      expect(notifRouteFrom({'v': '3', 'route': '/channels/se-maths'}), '/channels/se-maths');
      expect(notifRouteFrom({'v': '3', 'route': '/c/ABC234'}), '/c/ABC234');
      expect(notifRouteFrom({'v': '3', 'route': '/nb'}), '/nb');
      expect(notifRouteFrom({'v': '3', 'route': '/question/42'}), '/question/42');
      expect(notifRouteFrom({'v': '3', 'route': '/home'}), isNull); // just opens
      expect(notifRouteFrom({'v': '3', 'route': 'https://evil.example'}), isNull);
      expect(notifRouteFrom({'v': '3', 'route': '//evil'}), isNull);
      expect(notifRouteFrom({'kind': 'daily5'}), '/daily5');
      expect(notifRouteFrom({'kind': 'comeback'}), isNull);
    });

    test('a tap (cold start / offline): opened event, target saved, router told', () async {
      final api = FakeApi()..offline = true;
      final events = NotifEvents(prefs, () => api);
      notifTapRoute.value = null;
      final now = DateTime(2026, 12, 15, 20);
      await handleNotifOpen({'v': '3', 'sid': '77', 'route': '/nb'}, prefs, events, now: now);
      expect(notifTapRoute.value, '/nb');
      expect(readPendingRoute(prefs, now.add(const Duration(minutes: 5))), '/nb');
      expect(events.pending().single, containsPair('sid', 77));
      // too old: dropped
      expect(readPendingRoute(prefs, now.add(const Duration(hours: 1))), isNull);
      expect(prefs.getString(notifPendingKey), isNull);
      notifTapRoute.value = null;
    });

    test('before sign-in / onboarding the target waits as the pending link and is cleared when taken', () async {
      await storePendingRoute(prefs, '/daily5', DateTime.now());
      String? cleared;
      onPendingLinkTaken = (l) => cleared = l;
      pendingLink.value = '/daily5';
      expect(takePendingLink(), '/daily5');
      expect(cleared, '/daily5');
      pendingLink.value = '/not-a-route';
      expect(takePendingLink(), isNull);
      pendingLink.value = '/c/ABC234'; // challenge links still work
      expect(takePendingLink(), '/c/ABC234');
      onPendingLinkTaken = null;
    });
  });

  group('events', () {
    test('queued offline, sent in batches of 50 later, nb_lobby once a day', () async {
      final api = FakeApi()..offline = true;
      var now = DateTime.utc(2026, 12, 15, 19);
      final ev = NotifEvents(prefs, () => api, clock: () => now);
      for (var i = 1; i <= 60; i++) {
        await ev.add('received', sid: '$i');
      }
      await ev.add('received', sid: '5'); // duplicate
      await ev.add('opened', sid: 'x'); // no valid sid
      await ev.add('nb_lobby');
      await ev.add('nb_lobby');
      expect(ev.pending(), hasLength(61));
      api.offline = false;
      await ev.flush();
      expect(api.sentEvents, hasLength(61));
      expect(ev.pending(), isEmpty);
      now = now.add(const Duration(days: 1));
      await ev.add('nb_lobby');
      await ev.flush();
      expect(api.sentEvents.where((e) => e['type'] == 'nb_lobby'), hasLength(2));
    });
  });

  group('permission ask policy', () {
    final now = DateTime(2026, 12, 15);
    test('allowed: nothing; first time: sheet; re-ask once after 3 days; then settings only', () {
      expect(notifAskStep(allowed: true, asks: 0, lastAsk: null, now: now), NotifAskStep.none);
      expect(notifAskStep(allowed: null, asks: 0, lastAsk: null, now: now), NotifAskStep.none);
      expect(notifAskStep(allowed: false, asks: 0, lastAsk: null, now: now), NotifAskStep.sheetThenSystem);
      expect(
        notifAskStep(allowed: false, asks: 1, lastAsk: now.subtract(const Duration(days: 1)), now: now),
        NotifAskStep.settings,
      );
      expect(
        notifAskStep(allowed: false, asks: 1, lastAsk: now.subtract(const Duration(days: 3)), now: now),
        NotifAskStep.sheetThenSystem,
      );
      expect(
        notifAskStep(allowed: false, asks: 2, lastAsk: now.subtract(const Duration(days: 30)), now: now),
        NotifAskStep.settings,
      );
    });

    test('battery help brands', () {
      for (final b in ['xiaomi redmi', 'poco', 'tecno', 'infinix', 'itel', 'oppo', 'realme', 'vivo']) {
        expect(needsBatteryHelp(b), isTrue, reason: b);
      }
      expect(needsBatteryHelp('samsung'), isFalse);
      expect(needsBatteryHelp('google pixel'), isFalse);
    });
  });

  group('prefs (server, optimistic, offline queue)', () {
    late FakeApi api;
    late ProviderContainer c;
    var online = true;
    setUp(() {
      api = FakeApi();
      online = true;
      c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          isOnlineProvider.overrideWith((ref) => online),
          notifApiProvider.overrideWithValue(api),
        ],
      );
    });
    tearDown(() => c.dispose());

    test('turning one switch off never touches another', () async {
      await c.read(notifPrefsProvider.notifier).setSwitch('channels', false);
      await c.read(notifPrefsProvider.notifier).flush();
      final s = c.read(notifPrefsProvider);
      expect(s.channels, isFalse);
      expect([s.study, s.nb, s.challenges, s.announcements], everyElement(isTrue));
      expect(api.patches, [
        {'channels': false},
      ]);
      expect(api.calls.where((l) => l.startsWith('register')), isEmpty); // token untouched
    });

    test('offline: shown at once, kept on the phone, sent when back', () async {
      api.offline = true;
      final ctl = c.read(notifPrefsProvider.notifier);
      await ctl.setSwitch('study', false);
      await ctl.pauseWeek(true);
      expect(c.read(notifPrefsProvider).study, isFalse);
      expect(c.read(notifPrefsProvider).pausedAt(DateTime.now()), isTrue);
      expect(ctl.hasPending, isTrue);
      // a restart while offline keeps the change
      final c2 = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          isOnlineProvider.overrideWith((ref) => false),
          notifApiProvider.overrideWithValue(api),
        ],
      );
      expect(c2.read(notifPrefsProvider).study, isFalse);
      c2.dispose();
      api.offline = false;
      await ctl.refresh();
      expect(ctl.hasPending, isFalse);
      expect(api.patches.single, {'study': false, 'pause_week': true});
      final s = c.read(notifPrefsProvider);
      expect(s.pausedUntil, DateTime.parse(api.pauseIso));
      expect(s.study, isFalse);
    });

    test('pause week off clears the date; study time HH:MM only', () async {
      final ctl = c.read(notifPrefsProvider.notifier);
      await ctl.pauseWeek(true);
      await ctl.flush();
      await ctl.pauseWeek(false);
      await ctl.flush();
      expect(c.read(notifPrefsProvider).pausedUntil, isNull);
      await ctl.setStudyTime('25:00');
      await ctl.setStudyTime('18:30');
      await ctl.flush();
      expect(api.patches.last, {'study_time': '18:30'});
      expect(c.read(notifPrefsProvider).studyTime, '18:30');
    });
  });
}
