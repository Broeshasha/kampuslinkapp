import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/reminders/exact_reminders.dart';
import '../../data/reminders/nb_alarms.dart';
import '../../ui/fhemt/reminder_strings.dart';

/// Shown at most ONCE per phone (founder 5 Dec): never at first launch, never repeatedly.
const exactAskedKey = 'exact_alarm_asked_v1';

/// Asks for Android's "Alarms & reminders" permission IN CONTEXT: right after the student taps "Remind me" for a
/// Night Battle or sets a Daily 5 time. One short line explains why ([time], e.g. 20:20). Only when a reminder
/// switch is on, only on Android, only when the permission is missing, only once. Never throws.
/// If the student says no, reminders still come a few minutes late and Settings keeps the "Allow" button.
Future<void> askExactInContext(
  BuildContext context,
  WidgetRef ref, {
  required String time,
}) async {
  try {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final flags = ref.read(phase2FlagsProvider);
    if (!flags.exactReminders && !flags.nightBattle) return;
    final prefs = ref.read(sharedPrefsProvider);
    if (prefs.getBool(exactAskedKey) ?? false) return;
    final allowed = await ref.read(nbAlarmsProvider).exactAllowed();
    if (allowed != false) return; // allowed, or Android < 12 (null)
    await prefs.setBool(exactAskedKey, true);
    if (!context.mounted) return;
    final s = ReminderStrings.of(context);
    final yes = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.exactAskTitle,
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(s.exactAskBody(time)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(sheet).pop(true),
                child: Text(s.allowExact),
              ),
              TextButton(
                onPressed: () => Navigator.of(sheet).pop(false),
                child: Text(s.exactAskLater),
              ),
            ],
          ),
        ),
      ),
    );
    if (yes == true) await openExactAlarmSettings();
  } catch (_) {}
}
