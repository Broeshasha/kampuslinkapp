import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/config/founder.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/supabase/supabase_bootstrap.dart'
    show supabaseClientProvider;
import '../../data/push/push_test_me.dart';
import '../../data/push/push_registration.dart' show sendTestPush;
import '../../data/reminders/exact_plan.dart' show nbFirstId, nbIdSpan;
import '../../data/reminders/exact_reminders.dart';
import '../../data/reminders/nb_alarms.dart';
import '../../data/reminders/nb_reminder_runner.dart';
import '../../data/reminders/nb_server_reminder.dart';
import '../../data/reminders/phone_power.dart';
import '../../data/reminders/ramadan.dart';
import '../../data/reminders/reminder_state.dart' show algiersWall;
import '../../data/reminders/reminder_controller.dart';
import '../../features/night_battle/nb_reminder_pref.dart';

/// Founder-only "Test reminder now" (founder 5 Dec, after the missed Night Battle reminder). Hidden: only when
/// founderToolsProvider is true (debug builds or the founder's account). Students never see it. No secrets shown
/// (no token, no user id): only yes / no and counts.
const remindTestNowId = 7900;
const remindTestLaterId = 7901;
const remindTestDelay = Duration(seconds: 60);

/// One diagnostics line per fact. Never throws.
Future<List<String>> remindDiagnostics({
  required SharedPreferences prefs,
  required PhonePower power,
  required NbAlarms alarms,
}) async {
  final out = <String>[];
  Future<void> add(String label, Future<String> Function() read) async {
    try {
      out.add('$label: ${await read().timeout(const Duration(seconds: 12))}');
    } catch (e) {
      out.add('$label: ? (${e.runtimeType})');
    }
  }

  String yn(bool? v, [String yes = 'yes', String no = 'NO']) =>
      v == null ? '?' : (v ? yes : no);
  final android = FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  await add(
    'Notifications',
    () async => yn(await power.notificationsAllowed(), 'allowed', 'BLOCKED'),
  );
  await add('NB channel', () async {
    final list = await android?.getNotificationChannels();
    final c = list?.where((c) => c.id == nbChannelId).firstOrNull;
    if (c == null) {
      return 'not created yet (created by the first NB notification)';
    }
    return c.importance == Importance.none
        ? 'BLOCKED by the student'
        : 'on (importance ${c.importance.value})';
  });
  await add(
    'Exact alarms',
    () async => yn(
      await alarms.exactAllowed(),
      'allowed',
      'REFUSED (inexact, may be late)',
    ),
  );
  await add('Battery', () async {
    final s = await power.status();
    if (s == null) return '?';
    final opt = yn(
      s.optimised,
      'OPTIMISED (alarms/pushes may be held)',
      'not optimised',
    );
    return '$opt; brand ${s.brand.isEmpty ? '?' : s.brand}; Android SDK ${s.sdk}'
        '${needsAutoStart(s.brand) ? '; check Auto-start' : ''}';
  });
  await add('FCM token', () async {
    if (!firebaseUp()) return 'Firebase not started';
    final t = await FirebaseMessaging.instance.getToken();
    return t == null || t.isEmpty ? 'MISSING' : 'present';
  });
  await add('Topics (recorded)', () async {
    final t = prefs.getStringList(nbTopicsKey) ?? const [];
    final day = prefs.getString(nbTopicsDayKey) ?? '-';
    return '${t.isEmpty ? 'NONE' : t.join(', ')} (last full subscribe $day)';
  });
  await add(
    'tz.local',
    () async => '${tz.local.name} (reminders use Africa/Algiers explicitly)',
  );
  await add('Pending scheduled', () async {
    final p = await FlutterLocalNotificationsPlugin()
        .pendingNotificationRequests();
    final nb = p
        .where((r) => r.id >= nbFirstId && r.id < nbFirstId + nbIdSpan)
        .length;
    return '${p.length} (Night Battle: $nb)';
  });
  await add('NB plan', () async {
    final plan = readNbPlan(prefs);
    if (plan.isEmpty) return 'nothing planned';
    return plan.map((e) => '${e.gameId} at ${algiersHm(e.at)}').join(', ');
  });
  await add('NB choice', () async {
    final c = NbReminderPrefs.read(prefs);
    return 'every night ${c.everyNight ? 'on' : 'off'}; tonight days ${c.tonightDays.isEmpty ? '-' : (c.tonightDays.toList()..sort()).join(', ')}';
  });
  await add('Context', () async {
    final c = readExactContext(prefs);
    return 'nb switch ${c.nb ? 'on' : 'OFF'}; stream ${c.stream ?? 'NONE'}; lang ${c.lang}';
  });
  await add('Last run', () async => prefs.getString(nbLastRunKey) ?? '-');
  await add('Ramadan', () async {
    final r = RamadanConfig.read(prefs);
    if (r == null) return 'not set on the server (SQL 121)';
    final today = r.on(algiersWall(DateTime.now()));
    return '${r.from} .. ${r.to}${r.estimated ? ' (estimated)' : ''}'
        '${r.enabled ? '' : ' SWITCHED OFF'}; today: '
        '${today == null ? 'no' : 'YES (night quiet ${_hm(today.nightFrom)}, Night Battle ${_hm(today.nbStart)}, '
                  'channel pushes ${today.channelFrom == null ? '13:05-21:59' : '${_hm(today.channelFrom!)}-${_hm(today.channelTo!)}'})'}';
  });
  await add('Last push received', () async {
    final log = prefs.getStringList(pushReceivedLogKey) ?? const [];
    return log.isEmpty ? 'none yet' : '${log.last}  (before: ${log.length > 1 ? log.sublist(0, log.length - 1).reversed.join(' | ') : '-'})';
  });
  await add('NB on the server', () async {
    final last = prefs.getString(nbServerLastKey) ?? 'never answered';
    final waiting = prefs.getString(nbServerPendingKey);
    final day = prefs.getString(nbServerPushDayKey) ?? '-';
    return '$last; ${waiting == null ? 'nothing waiting' : 'WAITING to be sent'}; '
        'last server reminder night $day';
  });
  await add('NB pushes received', () async {
    final log = prefs.getStringList(nbPushLogKey) ?? const [];
    return log.isEmpty ? 'none yet' : log.join(' | ');
  });
  return out;
}

String _hm(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

class RemindDoctorTile extends ConsumerStatefulWidget {
  const RemindDoctorTile({super.key});

  @override
  ConsumerState<RemindDoctorTile> createState() => _RemindDoctorTileState();
}

class _RemindDoctorTileState extends ConsumerState<RemindDoctorTile> {
  List<String> _lines = const [];
  String _status = '';
  bool _busy = false;

  bool _founder() {
    try {
      return ref.watch(founderToolsProvider);
    } catch (_) {
      return false;
    }
  }

  Future<void> _diagnose() async {
    if (!mounted) return; // called after awaits: the page may be gone
    final lines = await remindDiagnostics(
      prefs: ref.read(sharedPrefsProvider),
      power: ref.read(phonePowerProvider),
      alarms: ref.read(nbAlarmsProvider),
    );
    if (mounted) setState(() => _lines = lines);
  }

  /// (a) one notification now, (b) one in 60 s through the Night Battle reminder's own scheduling code
  /// (LocalNbAlarms.schedule -> zonedScheduleSafe: exact when allowed, else inexact), (c) the diagnostics.
  Future<void> _testNow() async {
    setState(() {
      _busy = true;
      _status = 'Testing...';
    });
    // everything from ref before the first await (the page may close)
    final reminders = ref.read(reminderControllerProvider.notifier);
    final power = ref.read(phonePowerProvider);
    final alarms = ref.read(nbAlarmsProvider);
    final client = ref.read(supabaseClientProvider);
    try {
      // the app's plugin start (its tap handler) + Android 13+ permission
      await reminders.permissionGranted();
      await power.ensureNotifications();
      const channel = 'Night Battle';
      const description = 'Reminder before the Night Battle starts';
      await alarms.showNow(
        remindTestNowId,
        'Test 1/2: now',
        'If you see this, notifications work.',
        'nb:test',
        channelName: channel,
        channelDescription: description,
      );
      final at = DateTime.now().add(remindTestDelay);
      await alarms.schedule(
        remindTestLaterId,
        at,
        'Test 2/2: planned ${algiersHm(at)}',
        'Planned 60 s ago, like the Night Battle reminder.',
        'nb:test',
        channelName: channel,
        channelDescription: description,
      );
      final exact = await alarms.exactAllowed();
      // D17: the SAME server path as the real Night Battle reminder
      final server = await pushTestMe(client, 'nb', token: await _token());
      _status =
          'Planned for ${algiersHm(at)} (${exact == false ? 'INEXACT: may be late' : 'exact'}). '
          'Now close the app (swipe it away) and lock the phone.\n'
          'Server: ${server.join('\n')}';
    } catch (e) {
      _status = 'Error: ${e.runtimeType}';
    }
    await _diagnose();
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _token() async {
    try {
      if (firebaseUp()) {
        return await FirebaseMessaging.instance.getToken().timeout(
          const Duration(seconds: 10),
        );
      }
    } catch (_) {}
    return null;
  }

  /// SQL 129 push_test_me (channel: SQL 121 channel_push_test_me): the
  /// server checks the founder, queues ONE push of [kind] to this phone
  /// through the real path (next 15-minute server run, also in a quiet
  /// time) and says what the real push would do.
  Future<void> _serverTest(String kind) async {
    setState(() {
      _busy = true;
      _status = '${pushTestLabel(kind)} server test...';
    });
    final client = ref.read(supabaseClientProvider); // before the awaits
    final lines = await pushTestMe(client, kind, token: await _token());
    if (mounted) {
      setState(() {
        _busy = false;
        _status = lines.join('\n');
      });
    }
  }

  Future<void> _fcmTest() async {
    setState(() => _status = 'FCM test...');
    final line = await sendTestPush(ref);
    if (mounted) setState(() => _status = line);
  }

  @override
  Widget build(BuildContext context) {
    if (!_founder()) return const SizedBox.shrink();
    final small = Theme.of(context).textTheme.bodySmall;
    return Card(
      margin: const EdgeInsets.only(top: 24),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Founder only: reminder test',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('remind_test_now'),
              onPressed: _busy ? null : _testNow,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Test reminder now'),
            ),
            const SizedBox(height: 4),
            Text('Server test push (next 15-min run):', style: small),
            Wrap(
              spacing: 6,
              children: [
                for (final kind in pushTestKinds)
                  OutlinedButton(
                    key: Key('remind_test_server_$kind'),
                    onPressed: _busy ? null : () => _serverTest(kind),
                    child: Text(pushTestLabel(kind)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _fcmTest,
                    child: const Text('Send me an FCM test'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _diagnose,
                    child: const Text('Diagnostics'),
                  ),
                ),
              ],
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_status),
            ],
            if (_lines.isNotEmpty) ...[
              const SizedBox(height: 8),
              SelectableText(_lines.join('\n'), style: small),
            ],
          ],
        ),
      ),
    );
  }
}
