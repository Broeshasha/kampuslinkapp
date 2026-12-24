import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/notif_v2/notif_channels.dart';
import '../../data/notif_v2/notif_prefs.dart';
import '../../ui/max_width.dart';
import '../reminders/notif_permission.dart';
import '../social/social_alert_switches.dart';
import 'notif_strings.dart';

/// Me > Settings row (replaces the old «Study reminders» row in this build).
class NotifSettingsTile extends StatelessWidget {
  const NotifSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = NotifStrings.of(context);
    return ListTile(
      key: const ValueKey('notif-settings-tile'),
      leading: const Icon(Icons.notifications_active_outlined),
      title: Text(s.title),
      subtitle: Text(s.tileSub),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push('/profile/notifications'),
    );
  }
}

/// The phone side the screen shows (permission + blocked channels).
final notifPhoneStateProvider = FutureProvider.autoDispose<({bool? allowed, List<String> blocked})>(
  (ref) async {
    final p = ref.read(notifPlatformProvider);
    return (allowed: await p.notificationsAllowed(), blocked: await p.blockedChannels());
  },
);

/// Me > Settings > Notifications: 5 switches (1 per Android channel),
/// "Pause all for 1 week" (shows until when), the study time. Saved on the
/// server (optimistic, queued offline).
class NotifSettingsPage extends ConsumerStatefulWidget {
  const NotifSettingsPage({super.key});

  @override
  ConsumerState<NotifSettingsPage> createState() => _NotifSettingsPageState();
}

class _NotifSettingsPageState extends ConsumerState<NotifSettingsPage> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(notifPrefsProvider.notifier).refresh());
  }

  String _date(BuildContext context, DateTime d) {
    final l = d.toLocal();
    final m = MaterialLocalizations.of(context);
    return '${m.formatMediumDate(l)} ${m.formatTimeOfDay(TimeOfDay.fromDateTime(l), alwaysUse24HourFormat: true)}';
  }

  Future<void> _pickTime(NotifPrefs p) async {
    final now = p.studyTime?.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: now == null
          ? const TimeOfDay(hour: 18, minute: 30)
          : TimeOfDay(hour: int.parse(now[0]), minute: int.parse(now[1])),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null) return;
    String two(int v) => v.toString().padLeft(2, '0');
    await ref.read(notifPrefsProvider.notifier).setStudyTime('${two(t.hour)}:${two(t.minute)}');
  }

  @override
  Widget build(BuildContext context) {
    final s = NotifStrings.of(context);
    final p = ref.watch(notifPrefsProvider);
    final ctl = ref.read(notifPrefsProvider.notifier);
    final phone = ref.watch(notifPhoneStateProvider).value;
    final now = DateTime.now();
    final paused = p.pausedAt(now);
    final blocked = phone?.blocked ?? const <String>[];
    return Scaffold(
      appBar: AppBar(title: Text(s.title)),
      body: MaxWidth(
        child: ListView(
          children: [
            if (phone?.allowed == false)
              ListTile(
                key: const ValueKey('notif-phone-off'),
                leading: const Icon(Icons.notifications_off_outlined),
                title: Text(s.phoneOff),
                trailing: TextButton(
                  onPressed: () => ref.read(notifPermissionProvider).openSettings(),
                  child: Text(s.openSettings),
                ),
              ),
            for (final c in notifChannels)
              SwitchListTile(
                key: ValueKey('notif-switch-${c.pref}'),
                title: Text(s.switchTitle(c.pref)),
                subtitle: Text(blocked.contains(c.id) ? s.channelOff : s.switchSub(c.pref)),
                value: p.get(c.pref),
                onChanged: (v) => ctl.setSwitch(c.pref, v),
              ),
            // social features on for this student only (else nothing)
            const SocialAlertSwitches(),
            const Divider(),
            SwitchListTile(
              key: const ValueKey('notif-pause-week'),
              title: Text(s.pauseWeek),
              subtitle: paused ? Text(s.pausedUntil(_date(context, p.pausedUntil!))) : null,
              value: paused,
              onChanged: (v) => ctl.pauseWeek(v),
            ),
            ListTile(
              key: const ValueKey('notif-study-time'),
              leading: const Icon(Icons.schedule_rounded),
              title: Text(s.studyTime),
              subtitle: Text(p.studyTime ?? s.studyTimeAuto),
              trailing: p.studyTime == null
                  ? null
                  : TextButton(
                      onPressed: () => ctl.setStudyTime(null),
                      child: Text(s.studyTimeReset),
                    ),
              onTap: () => _pickTime(p),
            ),
            if (ctl.hasPending)
              Padding(
                key: const ValueKey('notif-waiting'),
                padding: const EdgeInsets.all(16),
                child: Text(s.waiting, style: Theme.of(context).textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
