import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/errors/result.dart';
import '../../data/providers.dart';
import '../../data/reminders/reminder_controller.dart';
import '../../data/reminders/reminder_state.dart';
import '../../ui/fhemt/core/core_loop.dart';
import 'exact_ask.dart';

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
  await reminders.updateSettings(enabled: true, time: time, days: everyDay);
  await reminders.requestPermission(); // Android 13+ dialog
}

/// Reminders already on (this phone): no need to ask.
bool remindersOn(WidgetRef ref) =>
    ref.read(reminderControllerProvider)?.enabled ?? false;

/// The prompt as a bottom sheet (after a finished «تحدي اليوم»).
Future<void> askReminderSlot(BuildContext context, WidgetRef ref) async {
  final slot = await showModalBottomSheet<String?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => SingleChildScrollView(
      child: ReminderPromptView(
        onChoose: (s) => Navigator.of(sheet).pop(s ?? ''),
      ),
    ),
  );
  if (slot == null) return; // closed without a choice: ask again another day
  await applyReminderSlot(ref, slot.isEmpty ? null : slot);
  final time = slot.isEmpty ? null : reminderSlotTimes[slot];
  if (time != null && context.mounted) {
    await askExactInContext(context, ref, time: time);
  }
}
