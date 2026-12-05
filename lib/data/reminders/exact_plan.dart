import 'package:flutter/foundation.dart' show immutable;

import 'quiet_rule.dart';
import 'reminder_state.dart' show algiersToUtc, algiersWall;

/// Pure decisions of the exact-time reminders (no I/O, unit-tested in
/// test/data/exact_plan_test.dart).
///
///  - Daily 5 reminder: at the student's slot, moved by the quiet rule to
///    the next allowed minute the same evening (skipped if none before
///    22:00), skipped today once today's Daily 5 is done, and skipped on a
///    Night Battle night when the Night Battle reminder is on and it would
///    ring within 10 minutes of the game start (the 20:30 clash).
///  - Night Battle reminder: [reminderMinutesBefore] before the start
///    (20:20), same quiet rule, never at or after the start.
///  - Ramadan (app_config 'ramadan' inside the [QuietRule]): a reminder at a
///    slot time (18:30 / 20:30 / 21:30) rings at the slot's Ramadan time
///    (21:15 / 22:15 / 22:45), the evening ends at 23:30, the Night Battle
///    clash is checked against the Ramadan start (21:45).

/// 'YYYY-MM-DD' of the Algiers day of [t].
String algiersDayKey(DateTime t) => QuietRule.isoDay(algiersWall(t));

/// Wall date (local DateTime, only y/m/d used) of an Algiers day key.
DateTime dayOfKey(String day) => DateTime.parse(day);

/// The minute of the Algiers day of [t].
int algiersMinute(DateTime t) {
  final w = algiersWall(t);
  return w.hour * 60 + w.minute;
}

/// "HH:MM" -> minutes, null if unreadable.
int? hmToMinutes(String? s) {
  final p = (s ?? '').split(':');
  if (p.length < 2) return null;
  final h = int.tryParse(p[0].trim());
  final m = int.tryParse(p[1].trim());
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

/// One game of a public day file (`v1/nb/<day>.json`).
@immutable
class NbGame {
  const NbGame({
    required this.id,
    required this.streams,
    required this.startsAt,
    this.subject = '',
    this.shared = false,
    this.bacNight = false,
  });

  static NbGame? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = '${j['id'] ?? ''}';
    final starts = j['starts_at'];
    if (id.isEmpty || starts is! num) return null;
    return NbGame(
      id: id,
      streams: [
        if (j['streams'] is List)
          for (final s in j['streams'] as List) '$s',
      ],
      startsAt: DateTime.fromMillisecondsSinceEpoch(
        starts.toInt(),
        isUtc: true,
      ),
      subject: '${j['subject'] ?? ''}',
      shared: j['shared'] == true,
      bacNight: j['bac_night'] == true,
    );
  }

  static List<NbGame> listFromDayFile(Object? file) => [
    if (file is Map && file['games'] is List)
      for (final g in file['games'] as List) ?NbGame.fromJson(g),
  ];

  final String id;
  final List<String> streams;
  final DateTime startsAt;
  final String subject;
  final bool shared, bacNight;

  /// The student of [stream] plays this game (own stream or shared night).
  bool forStream(String stream) => shared || streams.contains(stream);
}

/// v1/nb/schedule.json: the switch, the start time and the weekly rotation.
@immutable
class NbScheduleInfo {
  const NbScheduleInfo({
    this.enabled = false,
    this.startMinute = 20 * 60 + 30,
    this.reminderMinutesBefore = 10,
    this.gameWeekdays = const {1, 2, 3, 4, 6, 7},
    this.offDays = const {},
  });

  factory NbScheduleInfo.fromJson(Object? j) {
    if (j is! Map) return const NbScheduleInfo();
    const keys = {
      'mon': 1,
      'tue': 2,
      'wed': 3,
      'thu': 4,
      'fri': 5,
      'sat': 6,
      'sun': 7,
    };
    final rot = j['rotation'];
    final before = j['reminder_minutes_before'];
    return NbScheduleInfo(
      enabled: j['enabled'] == true,
      startMinute: hmToMinutes('${j['start'] ?? ''}') ?? 20 * 60 + 30,
      reminderMinutesBefore: before is num && before >= 0 && before <= 120
          ? before.toInt()
          : 10,
      gameWeekdays: rot is Map
          ? {
              for (final e in keys.entries)
                if (rot[e.key] != null) e.value,
            }
          : const {1, 2, 3, 4, 6, 7},
      offDays: {
        if (j['off_days'] is List)
          for (final d in j['off_days'] as List) '$d',
      },
    );
  }

  final bool enabled;
  final int startMinute;
  final int reminderMinutesBefore;

  /// ISO weekdays (Mon 1 .. Sun 7) with a game in the rotation.
  final Set<int> gameWeekdays;
  final Set<String> offDays;

  /// A game is expected on [day] (used for days whose day file is not on
  /// the phone yet).
  bool gameNight(String day) =>
      enabled &&
      !offDays.contains(day) &&
      gameWeekdays.contains(
        DateTime.utc(
          dayOfKey(day).year,
          dayOfKey(day).month,
          dayOfKey(day).day,
        ).weekday,
      );
}

/// Notification ids: study reminders 7100-7111 (+7199 test), waitlist
/// 7200, test push 7300; Night Battle 7400-7799 (from the game id, so the
/// local 20:20 reminder and the FCM backup share ONE id).
const nbFirstId = 7400;
const nbIdSpan = 400;

int nbNotificationId(String gameId) {
  // FNV-1a 32-bit: stable across runs and isolates (String.hashCode is not).
  var h = 0x811c9dc5;
  for (final c in gameId.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return nbFirstId + h % nbIdSpan;
}

const nbPayloadPrefix = 'nb:';

bool isNbPayload(String? payload) =>
    payload != null && payload.startsWith(nbPayloadPrefix);

/// Where a tap on the Night Battle reminder (payload `nb:<gameId>`) opens:
/// the Night Battle lobby (tonight's game, the way in when the room is open).
String nbRouteFor(String? payload) => '/nb';

/// The local Night Battle reminder time for [game] (UTC), null = none
/// (quiet until after the start, or already past).
DateTime? planNbReminder(
  NbGame game, {
  required QuietRule quiet,
  required int minutesBefore,
  required DateTime now,
}) {
  final wanted = game.startsAt.subtract(Duration(minutes: minutesBefore));
  final w = algiersWall(wanted);
  final day = DateTime(w.year, w.month, w.day);
  final minute = quiet.nextAllowed(day, w.hour * 60 + w.minute);
  if (minute == null) return null;
  final at = algiersToUtc(w.year, w.month, w.day, minute ~/ 60, minute % 60);
  if (!at.isBefore(game.startsAt) || !at.isAfter(now)) return null;
  return at;
}

/// Within this many minutes of the Night Battle start, a Daily 5 reminder
/// is a clash (day_sim.collisions uses the same 10 minutes).
const nbClashMinutes = 10;

/// The Daily 5 reminder plan (UTC times from planReminders) made exact:
/// quiet rule, Daily 5 done today, the Night Battle clash, Ramadan times.
/// [nbNight] = the Night Battle reminder is on AND there is a game for the
/// student that Algiers day ('YYYY-MM-DD').
/// [todaySlot] = today's reminder at the student's normal time (UTC) even
/// if that time has passed: in Ramadan its later time may still be ahead
/// (planReminders only keeps future times).
List<DateTime> adjustDaily5Plan(
  List<DateTime> plan, {
  required QuietRule quiet,
  required DateTime now,
  required bool daily5DoneToday,
  required bool Function(String day) nbNight,
  int nbStartMinute = 20 * 60 + 30,
  DateTime? todaySlot,
}) {
  final today = algiersDayKey(now);
  final out = <DateTime>[];
  final all = [
    if (todaySlot != null &&
        !plan.any((p) => algiersDayKey(p) == algiersDayKey(todaySlot)))
      todaySlot,
    ...plan,
  ];
  for (final at in all) {
    final w = algiersWall(at);
    final key = QuietRule.isoDay(w);
    if (daily5DoneToday && key == today) continue;
    final day = DateTime(w.year, w.month, w.day);
    final ramadan = quiet.ramadanOn(day);
    final hm =
        '${w.hour.toString().padLeft(2, '0')}:'
        '${w.minute.toString().padLeft(2, '0')}';
    final wanted = ramadan?.slotMinuteFor(hm) ?? w.hour * 60 + w.minute;
    final minute = quiet.nextAllowed(day, wanted);
    if (minute == null) continue;
    final start = ramadan?.nbStart ?? nbStartMinute;
    if (nbNight(key) && (minute - start).abs() <= nbClashMinutes) {
      continue;
    }
    final moved = algiersToUtc(
      w.year,
      w.month,
      w.day,
      minute ~/ 60,
      minute % 60,
    );
    if (moved.isAfter(now)) out.add(moved);
  }
  return out;
}

/// The FCM backup (data message {kind:'nb', game_id, starts_at}) shows a
/// notification unless the student already has one for that game
/// ([alreadyShown]: the local reminder is in the tray, or the backup was
/// shown before). It does NOT step aside just because a local reminder was
/// PLANNED: on budget phones that alarm is often held or killed, and the
/// backup exists for exactly that case (fix 5 Dec). Also: the reminder is
/// on for that night, not quiet time, and the game did not start more than
/// 5 minutes ago.
bool shouldShowNbPush({
  required String gameId,
  required DateTime startsAt,
  required DateTime now,
  required Set<String> alreadyShown,
  required bool remindOn,
  required String? quietReason,
}) =>
    gameId.isNotEmpty &&
    remindOn &&
    !alreadyShown.contains(gameId) &&
    quietReason == null &&
    now.isBefore(startsAt.add(const Duration(minutes: 5)));
