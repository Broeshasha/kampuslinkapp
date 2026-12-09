import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/reminders/exact_reminders.dart';
import '../../data/reminders/nb_alarms.dart' show openExactAlarmSettings;
import '../night_battle/nb_reminder_pref.dart';
import 'exact_ask.dart' show askExactInContext;
import '../../ui/fhemt/reminder_strings.dart';

/// Profile > Reminders, below the study reminder (switches p2_night_battle /
/// p2_exact_reminders; nothing is shown when both are off): the Night
/// Battle reminder, "Messages from Fhemt", the quiet-time line and, when
/// the phone refuses exact alarms, one line + a button.
class ExactReminderSettings extends ConsumerStatefulWidget {
  const ExactReminderSettings({super.key});

  @override
  ConsumerState<ExactReminderSettings> createState() =>
      _ExactReminderSettingsState();
}

class _ExactReminderSettingsState extends ConsumerState<ExactReminderSettings> {
  bool _nudgesOn = true;

  @override
  void initState() {
    super.initState();
    _nudgesOn =
        !(ref.read(sharedPrefsProvider).getBool(serverNudgesOffKey) ?? false);
    unawaited(ref.read(exactRemindersProvider.notifier).checkExact());
  }

  Future<void> _setNb(bool on) async {
    final exact = ref.read(exactRemindersProvider.notifier); // before the await
    await ref.read(nbReminderPrefsProvider.notifier).setEveryNight(on);
    unawaited(exact.changed());
    // same in-context check as the lobby / Home «Remind me» (permission,
    // exact alarms, battery: each asked once)
    if (on && mounted) await askExactInContext(context, ref, time: '20:20');
  }

  Future<void> _setNudges(bool on) async {
    setState(() => _nudgesOn = on);
    await ref.read(exactRemindersProvider.notifier).setServerNudges(on);
  }

  @override
  Widget build(BuildContext context) {
    final flags = ref.watch(exactFlagsProvider);
    if (!flags.nightBattle && !flags.exact) {
      return const SizedBox.shrink();
    }
    final s = ReminderStrings.of(context);
    final kc = context.kc;
    final secondary = TextStyle(color: kc.textSecondary);
    final nb = ref.watch(nbReminderPrefsProvider);
    final exactAllowed = ref.watch(exactRemindersProvider).exactAllowed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: KSpace.xl),
        if (flags.nightBattle)
          SwitchListTile(
            key: const Key('nb_reminder_switch'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.nightlight_round),
            title: Text(s.nbReminder),
            subtitle: Text(s.nbReminderSub('20:20')),
            value: nb.everyNight,
            onChanged: _setNb,
          ),
        if (flags.exact)
          SwitchListTile(
            key: const Key('server_nudges_switch'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.mark_chat_unread_outlined),
            title: Text(s.serverNudges),
            subtitle: Text(s.serverNudgesSub),
            value: _nudgesOn,
            onChanged: _setNudges,
          ),
        const SizedBox(height: KSpace.sm),
        Text(s.quietNote, style: secondary),
        if (exactAllowed == false) ...[
          const SizedBox(height: KSpace.sm),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 18, color: kc.textSecondary),
              const SizedBox(width: KSpace.sm),
              Expanded(child: Text(s.inexactNote, style: secondary)),
              TextButton(
                onPressed: openExactAlarmSettings,
                child: Text(s.allowExact),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
