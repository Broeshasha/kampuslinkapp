import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/night_battle/nb_reminder_pref.dart';
import '../../ui/fhemt/reminder_strings.dart';
import 'exact_plan.dart';
import 'nb_alarms.dart';
import 'nb_server_reminder.dart' show serverPushedOn;
import 'notification_ledger.dart' show shortHash;
import 'quiet_rule.dart';
import 'reminder_state.dart' show algiersWall;

/// Night Battle reminders on the phone: the local reminder 10 minutes
/// before each game of the student's stream on the nights they asked for,
/// and the FCM topics (backup). Runs in the app and in background isolates
/// (no Riverpod). Tested with fakes in test/data/exact_reminders_test.dart.

/// Planned local Night Battle reminders: "gameId|atMs|startsMs".
const nbLocalPlanKey = 'nb_local_plan_v1';

/// The texts each planned reminder was scheduled with: "gameId|sig". Same
/// game, time and texts at the next run -> no plugin call (ANR fix).
const nbLocalSigKey = 'nb_local_sig_v1';

/// FCM topics this phone is subscribed to.
const nbTopicsKey = 'nb_topics_v1';

/// Algiers day of the last full topic subscribe. Once a day every wanted
/// topic is subscribed again (idempotent): the record above may be wrong
/// after a reinstall (Android backup restores the settings, not the FCM
/// subscription) or a new FCM token.
const nbTopicsDayKey = 'nb_topics_day_v1';

/// Games whose FCM backup was shown (no second copy).
const nbPushShownKey = 'nb_push_shown_v1';

/// The last Night Battle pushes that reached this phone (founder
/// diagnostics): "dd HH:MM gameId -> shown | skip:(why)". Last 5.
const nbPushLogKey = 'nb_push_log_v1';

/// What the background isolates need from the app (written by the app):
/// "nb|exact|stream|lang" (switches as 0/1).
const exactContextKey = 'exact_rem_ctx_v1';

typedef NbPlanEntry = ({String gameId, DateTime at, DateTime startsAt});

List<NbPlanEntry> readNbPlan(SharedPreferences prefs) => [
  for (final line in prefs.getStringList(nbLocalPlanKey) ?? const <String>[])
    ?_parse(line),
];

NbPlanEntry? _parse(String line) {
  final p = line.split('|');
  if (p.length < 3) return null;
  final at = int.tryParse(p[1]);
  final starts = int.tryParse(p[2]);
  if (at == null || starts == null) return null;
  return (
    gameId: p[0],
    at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    startsAt: DateTime.fromMillisecondsSinceEpoch(starts, isUtc: true),
  );
}

Future<void> writeNbPlan(SharedPreferences prefs, List<NbPlanEntry> plan) =>
    prefs.setStringList(nbLocalPlanKey, [
      for (final e in plan)
        '${e.gameId}|${e.at.millisecondsSinceEpoch}|'
            '${e.startsAt.millisecondsSinceEpoch}',
    ]);

/// "HH:MM" of the Algiers wall clock of [t].
String algiersHm(DateTime t) {
  final w = algiersWall(t);
  return '${w.hour.toString().padLeft(2, '0')}:'
      '${w.minute.toString().padLeft(2, '0')}';
}

/// Today's «تحدي اليوم» finished on this phone (daily5_progress, written by
/// Daily5ProgressController). Readable in a background isolate.
bool daily5DoneIn(SharedPreferences prefs, String today) {
  try {
    final v = jsonDecode(prefs.getString('daily5_progress') ?? '');
    return v is Map && v['day'] == today && v['done'] == true;
  } catch (_) {
    return false;
  }
}

/// Result of one run: what the Daily 5 plan needs for the 20:30 clash.
class NbRunResult {
  const NbRunResult({
    this.active = false,
    this.schedule = const NbScheduleInfo(),
    this.knownNights = const {},
    this.choice = const NbReminderPrefs(),
  });

  /// Night Battle switch on and the student has a bac stream.
  final bool active;
  final NbScheduleInfo schedule;

  /// day -> a game for the student's stream (from the day files on the phone).
  final Map<String, bool> knownNights;
  final NbReminderPrefs choice;

  /// The Night Battle reminder is on for [day] AND there is a game for the
  /// student that night (day file, else the weekly rotation).
  bool clashNight(String day) =>
      active &&
      schedule.enabled &&
      choice.remindOn(day) &&
      (knownNights[day] ?? schedule.gameNight(day));
}

class NbReminderRunner {
  NbReminderRunner({
    required this.prefs,
    required this.alarms,
    required this.files,
    required this.quiet,
    required this.now,
    this.topics,
    this.onScheduled,
  });

  final SharedPreferences prefs;
  final NbAlarms alarms;
  final NbFiles files;
  final QuietRule quiet;
  final DateTime Function() now;

  /// null = do not touch the topics (background isolate).
  final NbTopics? topics;

  /// Analytics: a new reminder was planned ([at] = "HH:MM").
  final void Function(String kind, String at)? onScheduled;

  /// Days looked at: today and the next 2.
  static const daysAhead = 3;

  Future<NbRunResult> run({
    required bool nbFlag,
    required String? stream,
    required String lang,
    required bool daily5DoneToday,
  }) async {
    final t = now();
    final choice = NbReminderPrefs.read(prefs);
    final today = algiersDayKey(t);
    final active = nbFlag && stream != null;
    var schedule = const NbScheduleInfo();
    final known = <String, bool>{};
    final wanted = <(NbPlanEntry, bool)>[];
    if (active) {
      schedule = await files.schedule();
      if (schedule.enabled) {
        for (var i = 0; i < daysAhead; i++) {
          final day = algiersDayKey(t.add(Duration(days: i)));
          final games = await files.day(day);
          if (games == null) continue;
          final mine = [
            for (final g in games)
              if (g.forStream(stream)) g,
          ];
          known[day] = mine.isNotEmpty;
          if (!choice.remindOn(day)) continue;
          // SQL 129: the server reminder for that night already arrived:
          // no local alarm (the student gets ONE notification)
          if (serverPushedOn(prefs, day)) continue;
          for (final g in mine) {
            final at = planNbReminder(
              g,
              quiet: quiet,
              minutesBefore: schedule.reminderMinutesBefore,
              now: t,
            );
            if (at == null) continue;
            wanted.add((
              (gameId: g.id, at: at, startsAt: g.startsAt),
              day != today || !daily5DoneToday,
            ));
          }
        }
      }
    }
    await _apply(t, wanted, lang);
    await syncTopics(active && _anyFrom(choice, today) ? stream : null, today);
    return NbRunResult(
      active: active,
      schedule: schedule,
      knownNights: known,
      choice: choice,
    );
  }

  static bool _anyFrom(NbReminderPrefs c, String today) =>
      c.everyNight || c.tonightDays.any((d) => d.compareTo(today) >= 0);

  Future<void> _apply(
    DateTime t,
    List<(NbPlanEntry, bool)> wanted,
    String lang,
  ) async {
    final old = readNbPlan(prefs);
    final oldSigs = _readSigs();
    // Fired ones stay (cancelling would take them out of the tray) and
    // stay in the plan until an hour after the start (FCM dedupe).
    final kept = [
      for (final e in old)
        if (!e.at.isAfter(t) &&
            t.isBefore(e.startsAt.add(const Duration(hours: 1))))
          e,
    ];
    final keptIds = {for (final k in kept) k.gameId};
    final wantedIds = {
      for (final (e, _) in wanted)
        if (!keptIds.contains(e.gameId)) e.gameId,
    };
    // ANR fix: only pending reminders no longer wanted are cancelled; a
    // changed one is replaced by scheduling the same id again, an unchanged
    // one is not touched (each plugin call re-reads its whole list).
    for (final e in old) {
      if (e.at.isAfter(t) && !wantedIds.contains(e.gameId)) {
        await alarms.cancel(nbNotificationId(e.gameId));
      }
    }
    final s = ReminderStrings.forCode(lang);
    final plan = [...kept];
    final sigs = <String, String>{};
    // exact or inexact follows the "Alarms & reminders" permission at the
    // time of scheduling: a change of it schedules everything again
    // (recheckExact on resume). One cheap call, no list read.
    final exact = wanted.isEmpty
        ? null
        : await alarms.exactAllowed().catchError((Object _) => null);
    for (final (e, mentionDaily5) in wanted) {
      if (keptIds.contains(e.gameId) || sigs.containsKey(e.gameId)) continue;
      final title = s.nbTitle(algiersHm(e.startsAt));
      final body = mentionDaily5 ? s.nbBodyWithDaily5 : s.nbBody;
      final sig = shortHash(
        [
          title,
          body,
          s.nbChannel,
          s.nbChannelDescription,
          'exact=$exact',
        ].join('\u0001'),
      );
      final same =
          e.at.isAfter(t) &&
          oldSigs[e.gameId] == sig &&
          old.any((o) => o.gameId == e.gameId && o.at == e.at);
      if (!same) {
        await alarms.schedule(
          nbNotificationId(e.gameId),
          e.at,
          title,
          body,
          '$nbPayloadPrefix${e.gameId}',
          channelName: s.nbChannel,
          channelDescription: s.nbChannelDescription,
        );
      }
      sigs[e.gameId] = sig;
      plan.add(e);
      if (!old.any((o) => o.gameId == e.gameId && o.at == e.at)) {
        onScheduled?.call('nb', algiersHm(e.at));
      }
    }
    await writeNbPlan(prefs, plan);
    await prefs.setStringList(nbLocalSigKey, [
      for (final e in sigs.entries) '${e.key}|${e.value}',
    ]);
  }

  Map<String, String> _readSigs() => {
    for (final line in prefs.getStringList(nbLocalSigKey) ?? const <String>[])
      if (line.lastIndexOf('|') > 0)
        line.substring(0, line.lastIndexOf('|')):
            line.substring(line.lastIndexOf('|') + 1),
  };

  /// [stream] null = no topic wanted (all recorded ones are left).
  /// The app calls this OFF the planning run (D14, 8 Dec: subscribeToTopic
  /// hung on budget phones), the runner only when it was given [topics].
  Future<void> syncTopics(String? stream, String today) async {
    final client = topics;
    if (client == null) return;
    final want = stream == null ? <String>{} : {'nb_$stream', 'nb_shared'};
    final have = (prefs.getStringList(nbTopicsKey) ?? const <String>[]).toSet();
    // once a day: subscribe again even if the record says "done"
    final fresh = prefs.getString(nbTopicsDayKey) == today;
    final now = {...have};
    for (final x in have.difference(want)) {
      try {
        await client.unsubscribe(x);
        now.remove(x);
      } catch (_) {}
    }
    var allOk = true;
    for (final x in fresh ? want.difference(have) : want) {
      try {
        await client.subscribe(x);
        now.add(x);
      } catch (_) {
        allOk = false;
        if (!fresh) now.remove(x); // unknown: try again next run
      }
    }
    await prefs.setStringList(nbTopicsKey, now.toList()..sort());
    if (allOk && want.isNotEmpty) await prefs.setString(nbTopicsDayKey, today);
  }
}

/// The FCM backup arrived (data {kind:'nb', game_id, starts_at}): shown
/// unless the student already has a notification for that game (the local
/// reminder in the tray, or this backup shown before), the student asked
/// for that night and it is not quiet time. A still-pending local reminder
/// for the game is cancelled first (same id): the student never gets two.
/// Every arrival is logged for the founder diagnostics. Returns true when
/// shown. Never throws.
Future<bool> handleNbPush(
  Map<String, dynamic> data, {
  required SharedPreferences prefs,
  required NbAlarms alarms,
  required QuietRule quiet,
  required DateTime now,
}) async {
  if (data['kind'] != 'nb') return false;
  var why = 'error';
  var gameId = '';
  try {
    gameId = '${data['game_id'] ?? ''}';
    final ms = int.tryParse('${data['starts_at'] ?? ''}');
    if (gameId.isEmpty || ms == null) {
      why = 'skip:bad_message';
      return false;
    }
    final startsAt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    final ctx = readExactContext(prefs);
    final w = algiersWall(now);
    final id = nbNotificationId(gameId);
    final shownBefore = (prefs.getStringList(nbPushShownKey) ?? const [])
        .contains(gameId);
    final inTray = !shownBefore && await alarms.isShowing(id);
    final remindOn = NbReminderPrefs.read(prefs)
        .remindOn(algiersDayKey(startsAt));
    // SQL 129: the server reminder for that night already arrived
    if (serverPushedOn(prefs, algiersDayKey(startsAt))) {
      why = 'skip:server_push';
      return false;
    }
    final quietReason = quiet.reason(
      DateTime(w.year, w.month, w.day),
      w.hour * 60 + w.minute,
    );
    final show =
        ctx.nb &&
        shouldShowNbPush(
          gameId: gameId,
          startsAt: startsAt,
          now: now,
          alreadyShown: {if (shownBefore || inTray) gameId},
          remindOn: remindOn,
          quietReason: quietReason,
        );
    if (!show) {
      why = !ctx.nb
          ? 'skip:switch_off'
          : shownBefore
          ? 'skip:shown_before'
          : inTray
          ? 'skip:local_in_tray'
          : !remindOn
          ? 'skip:not_asked'
          : quietReason != null
          ? 'skip:quiet_$quietReason'
          : 'skip:too_late';
      return false;
    }
    final s = ReminderStrings.forCode(ctx.lang);
    final done = daily5DoneIn(prefs, algiersDayKey(now));
    // the local reminder may still be pending (alarm held by the phone):
    // cancel it so it never rings a second time later
    await alarms.cancel(id);
    await alarms.showNow(
      id,
      s.nbTitle(algiersHm(startsAt)),
      done ? s.nbBody : s.nbBodyWithDaily5,
      '$nbPayloadPrefix$gameId',
      channelName: s.nbChannel,
      channelDescription: s.nbChannelDescription,
    );
    final shown = [
      ...(prefs.getStringList(nbPushShownKey) ?? const <String>[]),
      gameId,
    ];
    await prefs.setStringList(
      nbPushShownKey,
      shown.length > 10 ? shown.sublist(shown.length - 10) : shown,
    );
    // now "planned" (shown): the app's next run does not plan it again
    await writeNbPlan(prefs, [
      for (final e in readNbPlan(prefs))
        if (e.gameId != gameId) e,
      (gameId: gameId, at: now.toUtc(), startsAt: startsAt),
    ]);
    final fired = prefs.getStringList(firedInboxKey) ?? <String>[];
    await prefs.setStringList(firedInboxKey, [...fired, 'nb_push']);
    why = 'shown';
    return true;
  } catch (_) {
    return false;
  } finally {
    await _logPush(prefs, now, gameId, why);
  }
}

/// Never throws.
Future<void> _logPush(
  SharedPreferences prefs,
  DateTime now,
  String gameId,
  String why,
) async {
  try {
    final w = algiersWall(now);
    final line =
        '${w.day.toString().padLeft(2, '0')} ${algiersHm(now)} '
        '${gameId.isEmpty ? '?' : gameId} -> $why';
    final log = [
      ...(prefs.getStringList(nbPushLogKey) ?? const <String>[]),
      line,
    ];
    await prefs.setStringList(
      nbPushLogKey,
      log.length > 5 ? log.sublist(log.length - 5) : log,
    );
  } catch (_) {}
}

/// Kinds shown by a background isolate, logged by the app at its next start.
const firedInboxKey = 'reminder_fired_inbox_v1';

typedef ExactContext = ({bool nb, bool exact, String? stream, String lang});

ExactContext readExactContext(SharedPreferences prefs) {
  final raw = prefs.getString(exactContextKey) ?? '';
  final parts = raw.split('|');
  if (parts.length < 4) {
    return (nb: false, exact: false, stream: null, lang: 'fr');
  }
  return (
    nb: parts[0] == '1',
    exact: parts[1] == '1',
    stream: parts[2].isEmpty ? null : parts[2],
    lang: parts[3].isEmpty ? 'fr' : parts[3],
  );
}

Future<void> writeExactContext(SharedPreferences prefs, ExactContext c) =>
    prefs.setString(
      exactContextKey,
      '${c.nb ? 1 : 0}|${c.exact ? 1 : 0}|${c.stream ?? ''}|${c.lang}',
    );
