import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../reminders/exact_ask.dart' show askExactInContext;
import 'nb_models.dart';
import 'nb_reminder_pref.dart';
import '../notif_v2/notif_ask.dart';

/// Time of tonight's reminder: 10 minutes before the game (Algiers clock),
/// 20:20 when the game is not known.
String nbReminderTime(NbGame? game) => game == null
    ? '20:20'
    : algiersTime(game.startsAt.subtract(const Duration(minutes: 10)));

/// «Remind me tonight» on / off: the ONE code path of the lobby switch and
/// the Home card / spotlight button. Turning it on first needs the
/// notification permission (refused: stays off + message + Settings), then
/// saves the choice (the exact reminders listen to it) and asks once for
/// exact alarms.
Future<void> setNbRemindTonight(
  BuildContext context,
  WidgetRef ref, {
  required String day,
  required bool on,
  String time = '20:20',
}) async {
  // turning ON needs the notification permission first (V2: a short reason
  // sheet before Android's dialog); refused = stays off
  if (on && !await askNotifAtMoment(context, ref, NotifAskReason.nb)) return;
  await ref.read(nbReminderPrefsProvider.notifier).setTonight(day, on);
  if (on && context.mounted) await askExactInContext(context, ref, time: time);
}

/// «Remind me every night» on / off (lobby), same ask.
Future<void> setNbRemindEveryNight(
  BuildContext context,
  WidgetRef ref, {
  required bool on,
  String time = '20:20',
}) async {
  if (on && !await askNotifAtMoment(context, ref, NotifAskReason.nb)) return;
  await ref.read(nbReminderPrefsProvider.notifier).setEveryNight(on);
  if (on && context.mounted) await askExactInContext(context, ref, time: time);
}
