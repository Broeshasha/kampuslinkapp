import 'dart:async';
import 'dart:ui' show DartPluginRegistrant, PlatformDispatcher;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, immutable;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/l10n/locale_controller.dart'
    show sharedPrefsProvider, supportedLanguageCodes, fallbackLanguageCode;
import '../../core/logging/logger.dart';
import '../../features/night_battle/nb_reminder_pref.dart';
import '../../ui/fhemt/events.dart';
import '../../ui/fhemt/reminder_strings.dart';
import '../catalog/catalog.dart' show catalogValueProvider;
import '../core_loop/daily5_progress.dart'
    show daily5ProgressProvider, bacStreamProvider;
import '../profile/waitlist_check.dart' show waitlistCallbackDispatcher;
import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../providers.dart' show kampusApiProvider;
import '../push/push_registration.dart' show pushTokenSyncProvider;
import 'exact_plan.dart';
import 'nb_alarms.dart';
import 'nb_reminder_runner.dart';
import 'nb_server_reminder.dart';
import 'quiet_rule.dart';
import 'ramadan.dart';
import 'reminder_controller.dart';
import 'reminder_state.dart' show algiersToUtc, algiersWall;

/// EXACT-TIME REMINDERS (founder decisions A-I, Dec 2026).
///  - Night Battle (switch p2_night_battle): local reminder at 20:20 on the
///    nights the student asked for + FCM topics `nb_<stream>` / nb_shared as a
///    backup (data message; shown only if the local one was not planned).
///  - Daily 5 (switch p2_exact_reminders): the existing study reminder at the
///    exact slot time, quiet rule, not after today's Daily 5, and not at
///    20:30 on a Night Battle night when the Night Battle reminder is on.
/// Both switches off = the app behaves exactly as before.

/// "Messages from Fhemt" (server pushes) turned off by the student.
const serverNudgesOffKey = 'server_nudges_off_v1';
const exactTask = 'kampuslink.exact_reminders';
const _exactTaskOnKey = 'exact_reminders_task_v1';
const _scheduledLoggedKey = 'reminder_scheduled_logged_v1';
const _firedLoggedKey = 'reminder_fired_logged_v1';

final nbAlarmsProvider = Provider<NbAlarms>(
  (ref) => LocalNbAlarms(initPlugin: false),
);

class FcmNbTopics implements NbTopics {
  @override
  Future<void> subscribe(String topic) => FirebaseMessaging.instance
      .subscribeToTopic(topic)
      .timeout(const Duration(seconds: 10));

  @override
  Future<void> unsubscribe(String topic) => FirebaseMessaging.instance
      .unsubscribeFromTopic(topic)
      .timeout(const Duration(seconds: 10));
}

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// null = no topics (web, tests). Firebase may not be started yet: that is
/// checked at EACH run ([firebaseUp]), never cached here (fix 5 Dec: the
/// first run after a cold start came before Firebase on slow phones, and a
/// cached null meant the topics were never subscribed in that session).
final nbTopicsProvider = Provider<NbTopics?>((ref) {
  if (!_android) return null;
  return FcmNbTopics();
});

bool firebaseUp() {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// The student's catalog (switches + bac stream) is loaded. Until then the
/// switches read "off" and the stream "none": planning then would cancel
/// the reminders and drop the topics (fix 5 Dec), so nothing is touched.
final exactCatalogReadyProvider = Provider<bool>((ref) {
  try {
    return ref.watch(catalogValueProvider) != null;
  } catch (_) {
    return true; // tests without a catalog: the overridden switches count
  }
});

/// SQL 129: app_config 'nb_server_reminder' is in the catalog and not
/// switched off = the server sends the Night Battle reminder (the FCM topics
/// are then dropped: D14). No key (129 not run) = the old topic backup.
final nbServerReminderOnProvider = Provider<bool>((ref) {
  try {
    final v = ref.watch(catalogValueProvider)?.config['nb_server_reminder'];
    return v is Map && v['enabled'] != false;
  } catch (_) {
    return false;
  }
});

/// SQL 129: the «Remind me» Night Battle choice on the server (queued,
/// retried, read back at start).
final nbServerSyncProvider = Provider<NbServerSync>((ref) {
  final sync = NbServerSync(
    prefs: ref.read(sharedPrefsProvider),
    set: () {
      final api = ref.read(kampusApiProvider);
      if (api == null || ref.read(authControllerProvider).userId == null) {
        return null;
      }
      return api.setNbReminder;
    },
    get: () {
      final api = ref.read(kampusApiProvider);
      if (api == null || ref.read(authControllerProvider).userId == null) {
        return null;
      }
      return api.getNbReminder;
    },
    now: () => ref.read(exactClockProvider)(),
    applyToPhone: (mode, day) async {
      final n = ref.read(nbReminderPrefsProvider.notifier);
      if (mode == 'every') {
        await n.setEveryNight(true);
      } else if (mode == 'tonight' && day != null) {
        await n.setTonight(day, true);
      }
    },
  );
  ref.onDispose(sync.dispose);
  return sync;
});

/// What the last planning run did (founder diagnostics), one line.
const nbLastRunKey = 'nb_last_run_v1';

final nbFetchProvider = Provider<NbFetch>((ref) => cdnJson);

/// The two switches for screens; never throws (no catalog / no sign-in in
/// some tests = both off).
final exactFlagsProvider = Provider<({bool nightBattle, bool exact})>((ref) {
  try {
    final f = ref.watch(phase2FlagsProvider);
    return (nightBattle: f.nightBattle, exact: f.exactReminders);
  } catch (_) {
    return (nightBattle: false, exact: false);
  }
});

/// Overridable clock (tests).
final exactClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

@immutable
class ExactStatus {
  const ExactStatus({this.exactAllowed});

  /// The phone allows exact alarms; false = reminders may come a few
  /// minutes late (one line in Settings); null = unknown / not Android.
  final bool? exactAllowed;
}

class ExactRemindersController extends Notifier<ExactStatus> {
  NbRunResult _last = const NbRunResult();
  bool _started = false;
  bool _fcmWired = false;
  Future<void> _queue = Future.value();

  @override
  ExactStatus build() => const ExactStatus();

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);
  DateTime _now() => ref.read(exactClockProvider)();

  Phase2Flags _flags() {
    try {
      return ref.read(phase2FlagsProvider);
    } catch (_) {
      return const Phase2Flags();
    }
  }

  String? _stream() {
    try {
      return ref.read(bacStreamProvider);
    } catch (_) {
      return null;
    }
  }

  String _lang() {
    final chosen = _prefs.getString('ui_language');
    if (chosen != null && supportedLanguageCodes.contains(chosen)) {
      return chosen;
    }
    try {
      final phone = PlatformDispatcher.instance.locale.languageCode;
      return supportedLanguageCodes.contains(phone)
          ? phone
          : fallbackLanguageCode;
    } catch (_) {
      return fallbackLanguageCode;
    }
  }

  /// App start (after ReminderController.start). Never throws.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
    await ref.read(reminderControllerProvider.notifier).refreshPlan();
    final flags = _flags();
    if (flags.nightBattle || flags.exactReminders) _logFired();
    // SQL 129: send what waited + read the server's choice (background)
    try {
      unawaited(ref.read(nbServerSyncProvider).start());
    } catch (_) {}
  }

  /// Settings changed, Daily 5 done, stream or switches changed.
  /// Before start() nothing is planned: start() (a moment after the first
  /// frame) plans with the newest inputs anyway (ANR fix: no plugin work
  /// while the app opens).
  Future<void> changed() async {
    if (!_started) return;
    await refresh();
    await ref.read(reminderControllerProvider.notifier).refreshPlan();
  }

  /// main.dart: Firebase just started. Topics + FCM wiring that were
  /// skipped by an earlier run are done now (only after start()).
  Future<void> firebaseReady() async {
    if (_started) await refresh();
  }

  bool _catalogReady() {
    try {
      return ref.read(exactCatalogReadyProvider);
    } catch (_) {
      return true;
    }
  }

  /// Plans the Night Battle reminders + topics, remembers the clash nights.
  /// Runs one at a time (two overlapping runs could undo each other's
  /// topics / alarms).
  /// ANR fix: calls that come while a run waits its turn share that run
  /// (start, firebaseReady, catalog ready, settings often come together);
  /// one that comes during a run gets ONE more run after it.
  Future<void> refresh() {
    final waiting = _waiting;
    if (waiting != null) return waiting;
    final next = _queue.then((_) {
      _waiting = null;
      return _refresh();
    });
    _waiting = next;
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void>? _waiting;

  Future<void> _refresh() async {
    try {
      if (!_catalogReady()) {
        await _prefs.setString(
          nbLastRunKey,
          '${_stamp()} waiting for the catalog',
        );
        return;
      }
      await _prefs.reload();
      // SQL 121: keep app_config 'ramadan' on the phone (background runs and the quiet rule read it)
      final config = ref.read(catalogValueProvider)?.config;
      if (config != null) await RamadanConfig.save(_prefs, config['ramadan']);
      final flags = _flags();
      // the stream is unknown for a moment (catalog refresh): keep the last one
      final stream = _stream() ?? readExactContext(_prefs).stream;
      final lang = _lang();
      await writeExactContext(_prefs, (
        nb: flags.nightBattle,
        exact: flags.exactReminders,
        stream: stream,
        lang: lang,
      ));
      final idle =
          !flags.nightBattle &&
          readNbPlan(_prefs).isEmpty &&
          (_prefs.getStringList(nbTopicsKey) ?? const []).isEmpty;
      if (!idle) {
        // (the app's plugin start: its tap handler must stay)
        await ref.read(reminderControllerProvider.notifier).permissionGranted();
        final runner = NbReminderRunner(
          prefs: _prefs,
          alarms: ref.read(nbAlarmsProvider),
          files: NbFiles(_prefs, ref.read(nbFetchProvider), _now),
          quiet: await QuietRule.load(null, RamadanConfig.read(_prefs)),
          now: _now,
          // D14 (8 Dec): no FCM topic call inside the planning run
          topics: null,
          onScheduled: _logScheduled,
        );
        _last = await runner.run(
          nbFlag: flags.nightBattle,
          stream: stream,
          lang: lang,
          daily5DoneToday: daily5DoneIn(_prefs, algiersDayKey(_now())),
        );
        _topicsLater(
          flags.nightBattle && stream != null && _last.choice.any
              ? stream
              : null,
        );
      }
      final plan = readNbPlan(_prefs)
          .where((e) => e.at.isAfter(_now()))
          .map((e) => algiersHm(e.at));
      await _prefs.setString(
        nbLastRunKey,
        '${_stamp()} nb=${flags.nightBattle ? 1 : 0} stream=${stream ?? '-'} '
        'planned=${plan.isEmpty ? '-' : plan.join(',')} '
        'firebase=${firebaseUp() ? 1 : 0}',
      );
      _wireFcm(flags.nightBattle);
      await _syncTask(flags.nightBattle && _last.choice.any);
      if (flags.nightBattle || flags.exactReminders) await checkExact();
    } catch (error) {
      appLog.warn('exact reminders: $error');
    }
  }

  /// App back on screen (sync_triggers): if the exact-alarm permission changed (the student allowed or removed it in
  /// the phone settings), plan everything again so exact / inexact follows the new state. Never throws.
  Future<void> recheckExact() async {
    final before = state.exactAllowed;
    await checkExact();
    if (before != null && before != state.exactAllowed) await refresh();
  }

  /// Exact-alarm permission (Settings line). Never throws.
  Future<void> checkExact() async {
    final allowed = await ref
        .read(nbAlarmsProvider)
        .exactAllowed()
        .catchError((Object _) => null);
    if (allowed != state.exactAllowed) {
      state = ExactStatus(exactAllowed: allowed);
    }
  }

  /// Hook of ReminderController.refreshPlan (switch p2_exact_reminders).
  Future<List<DateTime>> adjustDaily5(List<DateTime> plan, DateTime now) async {
    final out = adjustDaily5Plan(
      plan,
      quiet: await QuietRule.load(null, RamadanConfig.read(_prefs)),
      now: now,
      daily5DoneToday: daily5DoneIn(_prefs, algiersDayKey(now)),
      nbNight: _last.clashNight,
      nbStartMinute: _last.schedule.startMinute,
      todaySlot: _todaySlot(now),
    );
    final logged = (_prefs.getStringList(_scheduledLoggedKey) ?? const [])
        .toSet();
    final fresh = [
      for (final at in out)
        if (!logged.contains('d5|${at.toIso8601String()}')) at,
    ];
    if (fresh.isNotEmpty) {
      for (final at in fresh) {
        _logScheduled('daily5', algiersHm(at));
      }
      final keep = [
        ...logged,
        for (final at in fresh) 'd5|${at.toIso8601String()}',
      ]..sort();
      await _prefs.setStringList(
        _scheduledLoggedKey,
        keep.length > 30 ? keep.sublist(keep.length - 30) : keep,
      );
    }
    return out;
  }

  /// Today's reminder at the student's own time (UTC), even if passed (Ramadan
  /// moves slot times later), null = no reminder today.
  DateTime? _todaySlot(DateTime now) {
    try {
      final st = ref.read(reminderControllerProvider);
      if (st == null || !st.active) return null;
      final w = algiersWall(now);
      if (!st.studyDays.contains(w.weekday)) return null;
      return algiersToUtc(w.year, w.month, w.day, st.hour, st.minute);
    } catch (_) {
      return null;
    }
  }

  String _stamp() {
    final t = _now();
    return '${algiersDayKey(t).substring(5)} ${algiersHm(t)}';
  }

  void _logScheduled(String kind, String at) =>
      unawaited(P2Events.reminderScheduled(kind, at));

  /// reminder_fired: local reminders whose time passed since the last start
  /// (the phone cannot run code when a local notification rings) + the FCM
  /// backups shown by the background isolate.
  void _logFired() {
    try {
      final now = _now();
      final logged = (_prefs.getStringList(_firedLoggedKey) ?? const [])
          .toSet();
      final fresh = <String>[];
      for (final e in readNbPlan(_prefs)) {
        final key = 'nb|${e.gameId}';
        if (!e.at.isAfter(now) && !logged.contains(key)) fresh.add(key);
      }
      for (final s
          in _prefs.getStringList(reminderPlanKey) ?? const <String>[]) {
        final at = DateTime.tryParse(s);
        final key = 'd5|$s';
        if (at != null && !at.isAfter(now) && !logged.contains(key)) {
          fresh.add(key);
        }
      }
      final inbox = _prefs.getStringList(firedInboxKey) ?? const <String>[];
      for (final kind in inbox) {
        unawaited(P2Events.reminderFired(kind));
      }
      if (inbox.isNotEmpty) unawaited(_prefs.remove(firedInboxKey));
      if (fresh.isEmpty) return;
      for (final k in fresh) {
        unawaited(
          P2Events.reminderFired(k.startsWith('nb|') ? 'nb' : 'daily5'),
        );
      }
      final keep = [...logged, ...fresh];
      unawaited(
        _prefs.setStringList(
          _firedLoggedKey,
          keep.length > 40 ? keep.sublist(keep.length - 40) : keep,
        ),
      );
    } catch (_) {}
  }

  Future<void>? _topicJob;

  /// D14 (8 Dec, crash logs: threads stuck in subscribeToTopic on budget
  /// phones): the FCM topics are never on the start / planning path. Fire
  /// and forget, only once Firebase is up, one job at a time, 30 s max.
  /// The server reminder on (SQL 129) = no topic wanted: the recorded ones
  /// are left once (kl-live keeps sending to them for old app versions).
  void _topicsLater(String? stream) {
    final topics = ref.read(nbTopicsProvider);
    if (topics == null || _topicJob != null) return;
    if (topics is FcmNbTopics && !firebaseUp()) return; // firebaseReady
    final serverOn = ref.read(nbServerReminderOnProvider);
    final want = serverOn ? null : stream;
    final today = algiersDayKey(_now());
    final have = _prefs.getStringList(nbTopicsKey) ?? const <String>[];
    // nothing to subscribe, nothing recorded: no plugin call at all
    if (want == null && have.isEmpty) return;
    if (want == null && _prefs.getString(nbTopicsDayKey) == 'left $today') {
      return; // tried to leave today already
    }
    final runner = NbReminderRunner(
      prefs: _prefs,
      alarms: ref.read(nbAlarmsProvider),
      files: NbFiles(_prefs, ref.read(nbFetchProvider), _now),
      quiet: QuietRule.nightOnly(),
      now: _now,
      topics: topics,
    );
    _topicJob = Future(() async {
      if (want == null) await _prefs.setString(nbTopicsDayKey, 'left $today');
      await runner.syncTopics(want, today);
    }).timeout(const Duration(seconds: 30)).catchError((Object e) {
      appLog.warn('nb topics: $e');
    }).whenComplete(() => _topicJob = null);
  }

  void _wireFcm(bool nb) {
    if (_fcmWired || !nb || !_android) return;
    try {
      if (Firebase.apps.isEmpty) return; // next refresh
      _fcmWired = true;
      // App open: Android shows no push by itself; a data message never does.
      FirebaseMessaging.onMessage.listen((m) async {
        if (m.data['kind'] != 'nb') return;
        if (isServerNbPush(m.data)) {
          // SQL 129, app open: Android shows nothing by itself
          final s = ReminderStrings.forCode(_lang());
          final shown = await handleServerNbPush(
            m.data,
            prefs: _prefs,
            alarms: ref.read(nbAlarmsProvider),
            now: DateTime.now(),
            title: m.notification?.title,
            body: m.notification?.body,
            show: true,
            channelName: s.nbChannel,
            channelDescription: s.nbChannelDescription,
          );
          if (shown) _logFired();
          return;
        }
        final shown = await handleNbPush(
          m.data,
          prefs: _prefs,
          alarms: ref.read(nbAlarmsProvider),
          quiet: await QuietRule.load(null, RamadanConfig.read(_prefs)),
          now: DateTime.now(),
        );
        if (shown) _logFired();
      });
    } catch (error) {
      appLog.warn('nb fcm: $error');
    }
  }

  /// Daily WorkManager job: plans tomorrow's Night Battle reminder even if
  /// the app is not opened. Only while a Night Battle reminder is on.
  Future<void> _syncTask(bool on) async {
    if (!_android) return;
    final was = _prefs.getBool(_exactTaskOnKey) ?? false;
    if (on == was) return;
    try {
      // one dispatcher for the app's jobs (it routes [exactTask] here)
      await Workmanager().initialize(waitlistCallbackDispatcher);
      if (on) {
        await Workmanager().registerPeriodicTask(
          exactTask,
          exactTask,
          frequency: const Duration(hours: 24),
          constraints: Constraints(networkType: NetworkType.connected),
        );
      } else {
        await Workmanager().cancelByUniqueName(exactTask);
      }
      await _prefs.setBool(_exactTaskOnKey, on);
    } catch (error) {
      appLog.warn('exact reminders job: $error');
    }
  }

  /// Settings: "Messages from Fhemt" (server pushes) on / off.
  Future<void> setServerNudges(bool on) async {
    if (on) {
      await _prefs.remove(serverNudgesOffKey);
    } else {
      await _prefs.setBool(serverNudgesOffKey, true);
    }
    try {
      await ref.read(pushTokenSyncProvider)();
    } catch (_) {}
  }
}

final exactRemindersProvider =
    NotifierProvider<ExactRemindersController, ExactStatus>(
      ExactRemindersController.new,
    );

/// Called from the app's sync widget build (lib/app/sync_triggers.dart):
/// re-plan when the Night Battle choice, today's Daily 5, the stream or
/// the switches change.
void listenExactReminderTriggers(WidgetRef ref) {
  void again() =>
      unawaited(ref.read(exactRemindersProvider.notifier).changed());
  ref.listen(nbReminderPrefsProvider, (prev, next) {
    if (prev != next) {
      again();
      // SQL 129: the same choice on the server (queued while offline)
      unawaited(ref.read(nbServerSyncProvider).changed(next));
      // D16: a Night Battle reminder needs the push token on the server
      unawaited(ref.read(pushTokenSyncProvider)());
    }
  });
  // SQL 129: sign-in / network back -> what waited is sent
  ref.listen(kampusApiProvider, (prev, next) {
    if (prev == null && next != null) {
      unawaited(ref.read(nbServerSyncProvider).start());
    }
  });
  ref.listen(isOnlineProvider, (prev, next) {
    if (prev == false && next) unawaited(ref.read(nbServerSyncProvider).flush());
  });
  ref.listen(daily5ProgressProvider.select((p) => p.done), (prev, next) {
    if (next && prev != true) again();
  });
  ref.listen(bacStreamProvider, (prev, next) {
    if (prev != next) again();
  });
  ref.listen(
    phase2FlagsProvider.select((f) => (f.nightBattle, f.exactReminders)),
    (prev, next) {
      if (prev != next) again();
    },
  );
  // the catalog arrived: the run that waited for it plans now
  ref.listen(exactCatalogReadyProvider, (prev, next) {
    if (next && prev != true) again();
  });
}

/// WorkManager background isolate: re-plans the Night Battle reminders
/// (no topics, no analytics). Never throws.
Future<void> runExactRemindersTask() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    final ctx = readExactContext(prefs);
    if (!ctx.nb) return;
    final runner = NbReminderRunner(
      prefs: prefs,
      alarms: LocalNbAlarms(),
      files: NbFiles(prefs, cdnJson, DateTime.now),
      quiet: await QuietRule.load(null, RamadanConfig.read(prefs)),
      now: DateTime.now,
    );
    await runner.run(
      nbFlag: true,
      stream: ctx.stream,
      lang: ctx.lang,
      daily5DoneToday: daily5DoneIn(prefs, algiersDayKey(DateTime.now())),
    );
  } catch (_) {}
}

/// FCM background isolate (app in the background or closed): the Night
/// Battle backup message. Registered in main.dart after Firebase starts.
@pragma('vm:entry-point')
Future<void> nbPushBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    // D18: every push that reaches the phone (founder diagnostics)
    await recordPushArrival(prefs, message.data, DateTime.now());
    if (message.data['kind'] != 'nb') return;
    if (isServerNbPush(message.data)) {
      // SQL 129: Android shows the push itself; tonight's own alarm goes
      await handleServerNbPush(
        message.data,
        prefs: prefs,
        alarms: LocalNbAlarms(),
        now: DateTime.now(),
      );
      return;
    }
    await handleNbPush(
      message.data,
      prefs: prefs,
      alarms: LocalNbAlarms(),
      quiet: await QuietRule.load(null, RamadanConfig.read(prefs)),
      now: DateTime.now(),
    );
  } catch (_) {}
}

var _arrivalsWired = false;

/// main.dart, once Firebase is ready (Android only).
void registerNbPushHandler() {
  if (!_android) return;
  try {
    if (Firebase.apps.isEmpty) return;
    FirebaseMessaging.onBackgroundMessage(nbPushBackgroundHandler);
    if (_arrivalsWired) return;
    _arrivalsWired = true;
    // D18: app open = the foreground stream (every kind)
    FirebaseMessaging.onMessage.listen((m) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await recordPushArrival(prefs, m.data, DateTime.now(), foreground: true);
      } catch (_) {}
    });
  } catch (error) {
    appLog.warn('nb push handler: $error');
  }
}
