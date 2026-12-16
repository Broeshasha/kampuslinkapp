import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/providers.dart';
import '../../data/reminders/ramadan.dart';
import '../../data/reminders/reminder_controller.dart';
import '../../data/reminders/reminder_state.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import 'exact_ask.dart';
import '../../ui/responsive.dart';
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../../data/notif_v2/notif_prefs.dart';
import '../notif_v2/notif_ask.dart';

/// The student's choice in «ذكّرني غدًا؟»: [slot] = after_school /
/// after_dinner / late_evening, null = "not now". Saves the slot on the
/// server (SQL 81, best effort), turns the reminder on at the slot's time
/// (queued offline) and only THEN asks for the phone's permission.
Future<void> applyReminderSlot(WidgetRef ref, String? slot) async {
  final api = ref.read(kampusApiProvider);
  if (api != null) unawaited(guard(() => api.setReminderSlot(slot)));
  Analytics.log('reminder_prompt', {'slot': slot ?? 'not_now'});
  final time = slot == null ? null : reminderSlotTimes[slot];
  if (time == null) return;
  final reminders = ref.read(reminderControllerProvider.notifier);
  if (ref.read(notifV2Provider)) {
    // Notifications V2: the study time lives on the server (kl_notif_prefs);
    // the local state below only keeps the Home card's «Reminder: 18:30»
    // (it plans nothing on the phone in this build)
    final notif = ref.read(notifPrefsProvider.notifier);
    await reminders.updateSettings(enabled: true, time: time, days: everyDay);
    await notif.setStudyTime(time);
    return;
  }
  await reminders.updateSettings(enabled: true, time: time, days: everyDay);
  await reminders.requestPermission(); // Android 13+ dialog
}

/// Reminders already on (this phone): no need to ask.
bool remindersOn(WidgetRef ref) =>
    ref.read(reminderControllerProvider)?.enabled ?? false;

/// The prompt as a bottom sheet (after a finished «تحدي اليوم»).
Future<void> askReminderSlot(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  final slot = await showFSheet<String?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => SingleChildScrollView(
      child: ReminderPromptView(
        times: shownSlotTimes(prefs, DateTime.now()),
        onChoose: (s) => Navigator.of(sheet).pop(s ?? ''),
      ),
    ),
  );
  if (slot == null) return; // closed without a choice: ask again another day
  if (!context.mounted) return; // the page is gone: ref is no longer usable
  // a time chosen: the permission first; refused = the reminder stays off
  if (slot.isNotEmpty && !await askNotifAtMoment(context, ref, NotifAskReason.study)) return;
  await applyReminderSlot(ref, slot.isEmpty ? null : slot);
  final time = slot.isEmpty ? null : reminderSlotTimes[slot];
  if (time != null && context.mounted) {
    await askExactInContext(
      context,
      ref,
      time: shownReminderTime(time, prefs, DateTime.now()),
    );
  }
}

/// The slot whose time is [time] ("18:30" -> 'after_school'), or null.
String? slotForTime(String? time) {
  for (final e in reminderSlotTimes.entries) {
    if (e.value == time) return e.key;
  }
  return null;
}

/// The same choice from the Home «تحدي اليوم» card ("Reminder: 18:30" /
/// "Set a reminder time"): the current slot is pre-selected; a choice is
/// saved exactly like after the first Daily 5 ([applyReminderSlot], then
/// the exact-alarm ask once); "Not now" or closing changes nothing.
Future<void> changeReminderSlot(BuildContext context, WidgetRef ref) async {
  final now = ref.read(reminderControllerProvider);
  final current = now != null && now.enabled
      ? slotForTime(now.studyTime)
      : null;
  final title = FhemtStrings.of(context).reminderTime;
  final prefs = ref.read(sharedPrefsProvider);
  final slot = await showFSheet<String?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => SingleChildScrollView(
      child: ReminderPromptView(
        title: title,
        initial: current,
        times: shownSlotTimes(prefs, DateTime.now()),
        onChoose: (s) => Navigator.of(sheet).pop(s ?? ''),
      ),
    ),
  );
  if (slot == null || slot.isEmpty) return;
  if (!context.mounted) return; // the page is gone: ref is no longer usable
  // the permission first; refused = nothing changes (message + Settings)
  if (!await askNotifAtMoment(context, ref, NotifAskReason.study)) return;
  await applyReminderSlot(ref, slot);
  final time = reminderSlotTimes[slot];
  if (time != null && context.mounted) {
    await askExactInContext(
      context,
      ref,
      time: shownReminderTime(time, prefs, DateTime.now()),
    );
  }
}
