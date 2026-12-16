import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/phase2_flags.dart';
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/reminders/exact_reminders.dart';
import '../../data/reminders/nb_alarms.dart';
import '../../data/reminders/phone_power.dart';
import '../../ui/fhemt/reminder_strings.dart';
import '../../ui/responsive.dart';

/// Shown at most ONCE per phone (founder 5 Dec): never at first launch, never repeatedly.
const exactAskedKey = 'exact_alarm_asked_v1';

/// The battery part of the same sheet, also once per phone (founder 5 Dec, after the missed Night Battle reminder).
const batteryAskedKey = 'battery_ask_v1';

/// What the «Allow Fhemt to remind you» sheet must offer; null = nothing to ask. Pure (tested).
/// [exactAllowed] / [optimised]: null = unknown -> never asked. Each part is asked once ([exactAsked], [batteryAsked]).
({bool exact, bool battery, bool autoStart})? remindAskPlan({
  required bool? exactAllowed,
  required bool exactAsked,
  required bool? optimised,
  required bool batteryAsked,
  required String brand,
}) {
  final exact = exactAllowed == false && !exactAsked;
  final battery = optimised == true && !batteryAsked;
  if (!exact && !battery) return null;
  return (
    exact: exact,
    battery: battery,
    autoStart: battery && needsAutoStart(brand),
  );
}

/// Right after the student turns a reminder ON (Night Battle «Remind me», a Daily 5 time): makes sure the
/// reminder can really ring. 1) Android 13+ notification permission (system dialog, only when missing).
/// 2) ONE sheet «Allow Fhemt to remind you», only for what is missing: exact alarms ("Alarms & reminders") and /
/// or battery optimisation (+ one "Auto-start" line on budget brands). Each part asked once per phone, never
/// nags. Only on Android, only when a reminder switch is on. Never throws.
Future<void> askExactInContext(
  BuildContext context,
  WidgetRef ref, {
  required String time,
}) async {
  try {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    // Notifications V2: no exact alarms; permission + battery help come from
    // askNotifAtMoment (notif_ask.dart)
    if (ref.read(notifV2Provider)) return;
    final flags = ref.read(phase2FlagsProvider);
    if (!flags.exactReminders && !flags.nightBattle) return;
    final power = ref.read(phonePowerProvider);
    // everything from ref before the first await (the page may close)
    final prefs = ref.read(sharedPrefsProvider);
    final alarms = ref.read(nbAlarmsProvider);
    // a reminder without the notification permission never shows (Android 13+)
    await power.ensureNotifications();
    final exactAsked = prefs.getBool(exactAskedKey) ?? false;
    final batteryAsked = prefs.getBool(batteryAskedKey) ?? false;
    if (exactAsked && batteryAsked) return;
    final status = batteryAsked ? null : await power.status();
    final plan = remindAskPlan(
      exactAllowed: exactAsked
          ? null
          : await alarms.exactAllowed(),
      exactAsked: exactAsked,
      optimised: status?.optimised,
      batteryAsked: batteryAsked,
      brand: status?.brand ?? '',
    );
    if (plan == null) return;
    if (plan.exact) await prefs.setBool(exactAskedKey, true);
    if (plan.battery) await prefs.setBool(batteryAskedKey, true);
    if (!context.mounted) return;
    await showFSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => _ReadySheet(
        time: time,
        exact: plan.exact,
        battery: plan.battery,
        autoStart: plan.autoStart,
        onExact: openExactAlarmSettings,
        onBattery: power.openAppSettings,
      ),
    );
  } catch (_) {}
}

class _ReadySheet extends StatefulWidget {
  const _ReadySheet({
    required this.time,
    required this.exact,
    required this.battery,
    required this.autoStart,
    required this.onExact,
    required this.onBattery,
  });

  final String time;
  final bool exact;
  final bool battery;
  final bool autoStart;
  final Future<void> Function() onExact;
  final Future<void> Function() onBattery;

  @override
  State<_ReadySheet> createState() => _ReadySheetState();
}

class _ReadySheetState extends State<_ReadySheet> {
  bool _exactDone = false;
  bool _batteryDone = false;

  @override
  Widget build(BuildContext context) {
    final s = ReminderStrings.of(context);
    final theme = Theme.of(context);
    Widget step(
      String label,
      bool done,
      Future<void> Function() open,
      VoidCallback mark,
    ) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: done
          ? OutlinedButton.icon(
              onPressed: open,
              icon: const Icon(Icons.check_rounded),
              label: Text(label),
            )
          : FilledButton(
              onPressed: () async {
                setState(mark);
                await open();
              },
              child: Text(label),
            ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.battery ? s.readyTitle : s.exactAskTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              widget.battery
                  ? s.readyBody(widget.time)
                  : s.exactAskBody(widget.time),
            ),
            if (widget.exact)
              step(
                s.allowExact,
                _exactDone,
                widget.onExact,
                () => _exactDone = true,
              ),
            if (widget.battery) ...[
              step(
                s.allowBattery,
                _batteryDone,
                widget.onBattery,
                () => _batteryDone = true,
              ),
              const SizedBox(height: 6),
              Text(s.batteryHint, style: theme.textTheme.bodySmall),
              if (widget.autoStart) ...[
                const SizedBox(height: 4),
                Text(s.autoStartHint, style: theme.textTheme.bodySmall),
              ],
            ],
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.exactAskLater),
            ),
          ],
        ),
      ),
    );
  }
}
