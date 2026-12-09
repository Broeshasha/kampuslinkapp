import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/night_battle/nb_reminder_pref.dart';
import 'exact_plan.dart';
import 'nb_alarms.dart';
import 'nb_reminder_runner.dart';
import 'reminder_state.dart' show algiersWall;

/// SQL 129 (founder items D12-D18, 8 Dec 2026): the Night Battle reminder is
/// sent by the SERVER (kl-push, kind 'nb', 15 minutes before the start). The
/// phone's own alarm stays as an extra; only ONE notification shows.
///
///  - [NbServerSync]: the «Remind me» choice is saved on the server as well
///    as on the phone (set_nb_reminder), queued while offline and retried,
///    read back at start (get_nb_reminder: a new phone gets its choice back).
///  - [handleServerNbPush]: the server push arrived: tonight's local alarm is
///    dropped (pending or in the tray), the FCM topic backup for tonight is
///    skipped, the app shows it itself only when it is open (Android shows a
///    push by itself only when the app is not on screen).
///  - [recordPushArrival]: every push that reaches the phone is written down
///    (founder diagnostics: "last push received").

/// Algiers day ('YYYY-MM-DD') whose server Night Battle reminder arrived.
const nbServerPushDayKey = 'nb_server_push_day_v1';

/// The last pushes that reached this phone: "dd HH:MM kind[ test][ fg]". Last 5.
const pushReceivedLogKey = 'push_received_log_v1';

/// The outbox of the «Remind me» choice: {"mode", "day", "seq"}.
const nbServerPendingKey = 'nb_server_pending_v1';

/// What the server answered last (diagnostics): "dd HH:MM mode[ day]".
const nbServerLastKey = 'nb_server_last_v1';

/// Notification id of the server Night Battle reminder when the app shows it
/// itself (app open). Inside the Night Battle range, one per night.
int nbServerNotificationId(String day) => nbNotificationId('server-$day');

String _stamp(DateTime now) {
  final w = algiersWall(now);
  return '${w.day.toString().padLeft(2, '0')} ${algiersHm(now)}';
}

/// Never throws.
Future<void> recordPushArrival(
  SharedPreferences prefs,
  Map<String, dynamic> data,
  DateTime now, {
  bool foreground = false,
}) async {
  try {
    final kind = '${data['kind'] ?? 'push'}';
    final line =
        '${_stamp(now)} $kind'
        '${data['test'] == '1' || data['test'] == true ? ' test' : ''}'
        '${foreground ? ' (app open)' : ''}';
    final log = [
      ...(prefs.getStringList(pushReceivedLogKey) ?? const <String>[]),
      line,
    ];
    await prefs.setStringList(
      pushReceivedLogKey,
      log.length > 5 ? log.sublist(log.length - 5) : log,
    );
  } catch (_) {}
}

/// The server sends {kind:'nb', source:'server', day}; the kl-live topic
/// backup sends {kind:'nb', game_id, starts_at} (handled by handleNbPush).
bool isServerNbPush(Map<String, dynamic> data) =>
    data['kind'] == 'nb' && data['source'] == 'server';

/// The server Night Battle reminder arrived. Not a test: tonight's local
/// alarms are cancelled (a pending one never rings, one already in the tray
/// is removed: the server one replaces it), the night is marked (the next
/// planning run and the topic backup skip it). [show] (app open: Android
/// shows nothing by itself) = the app shows it on the Night Battle channel.
/// Returns true when the app showed it. Never throws.
Future<bool> handleServerNbPush(
  Map<String, dynamic> data, {
  required SharedPreferences prefs,
  required NbAlarms alarms,
  required DateTime now,
  String? title,
  String? body,
  bool show = false,
  String channelName = 'Night Battle',
  String channelDescription = 'Reminder before the Night Battle starts',
}) async {
  if (!isServerNbPush(data)) return false;
  final test = data['test'] == '1' || data['test'] == true;
  var why = 'error';
  final today = algiersDayKey(now);
  final raw = '${data['day'] ?? ''}';
  final day = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) ? raw : today;
  try {
    if (!test) {
      await prefs.setString(nbServerPushDayKey, day);
      final plan = readNbPlan(prefs);
      for (final e in plan) {
        if (algiersDayKey(e.startsAt) == day) {
          await alarms.cancel(nbNotificationId(e.gameId));
        }
      }
      // "fired" now: the planning run keeps them and never plans them again
      await writeNbPlan(prefs, [
        for (final e in plan)
          if (algiersDayKey(e.startsAt) == day && e.at.isAfter(now))
            (gameId: e.gameId, at: now.toUtc(), startsAt: e.startsAt)
          else
            e,
      ]);
    }
    if (show && (title ?? '').isNotEmpty) {
      await alarms.showNow(
        nbServerNotificationId(day),
        title!,
        body ?? '',
        '${nbPayloadPrefix}server-$day',
        channelName: channelName,
        channelDescription: channelDescription,
      );
      why = test ? 'test shown' : 'server shown';
      return true;
    }
    why = test ? 'test (Android shows it)' : 'server (Android shows it)';
    return false;
  } catch (_) {
    return false;
  } finally {
    try {
      final log = [
        ...(prefs.getStringList(nbPushLogKey) ?? const <String>[]),
        '${_stamp(now)} server-$day -> $why',
      ];
      await prefs.setStringList(
        nbPushLogKey,
        log.length > 5 ? log.sublist(log.length - 5) : log,
      );
    } catch (_) {}
  }
}

/// The server already reminded the student for [day] (so no local alarm and
/// no topic backup for that night).
bool serverPushedOn(SharedPreferences prefs, String day) =>
    prefs.getString(nbServerPushDayKey) == day;

/// The phone's choice in the server's words: ('every', null),
/// ('tonight', day) (the first asked night from today), ('off', null).
(String, String?) nbServerMode(NbReminderPrefs c, String today) {
  if (c.everyNight) return ('every', null);
  final days = c.tonightDays.where((d) => d.compareTo(today) >= 0).toList()
    ..sort();
  return days.isEmpty ? ('off', null) : ('tonight', days.first);
}

typedef NbSetRemote =
    Future<Map<String, dynamic>> Function(String mode, String? day);
typedef NbGetRemote = Future<Map<String, dynamic>> Function();

/// The «Remind me» choice on the server. Pure Dart (tested with fakes):
/// the app gives it the calls (null = no account / no client yet).
class NbServerSync {
  NbServerSync({
    required this.prefs,
    required this.set,
    required this.get,
    required this.now,
    required this.applyToPhone,
    this.backoff = _backoff,
  });

  final SharedPreferences prefs;
  final NbSetRemote? Function() set;
  final NbGetRemote? Function() get;
  final DateTime Function() now;

  /// Server choice -> the phone (a new phone / reinstall). The phone's
  /// notifier is used so every screen updates.
  final Future<void> Function(String mode, String? day) applyToPhone;
  final Duration Function(int failures) backoff;

  static Duration _backoff(int n) => switch (n) {
    <= 1 => const Duration(seconds: 5),
    2 => const Duration(seconds: 30),
    3 => const Duration(minutes: 2),
    4 => const Duration(minutes: 10),
    _ => const Duration(minutes: 15),
  };

  Future<void>? _flushing;
  Timer? _retry;
  int _failures = 0;
  int _seq = 0;
  bool _applying = false;

  Map<String, dynamic>? pending() {
    try {
      final v = jsonDecode(prefs.getString(nbServerPendingKey) ?? '');
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// The phone's choice changed (any «Remind me» switch): queued + sent in
  /// the background. Never waits for the network.
  Future<void> changed(NbReminderPrefs choice) async {
    if (_applying) return; // the read-back itself
    final (mode, day) = nbServerMode(choice, algiersDayKey(now()));
    final seq = DateTime.now().microsecondsSinceEpoch + (++_seq);
    await prefs.setString(
      nbServerPendingKey,
      jsonEncode({'mode': mode, 'day': day, 'seq': seq}),
    );
    unawaited(flush());
  }

  /// Sends the queued choice (one pass at a time). Never throws.
  Future<void> flush() =>
      _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    final p = pending();
    final call = set();
    if (p == null || call == null) return;
    try {
      final r = await call('${p['mode']}', p['day'] as String?);
      _last(r);
      final error = r['error'];
      if (r['ok'] != true && error != 'bad_mode' && error != 'bad_day') {
        throw Exception('$error');
      }
      _failures = 0;
      if (pending()?['seq'] == p['seq']) await prefs.remove(nbServerPendingKey);
    } catch (_) {
      _failures++;
      _retry?.cancel();
      _retry = Timer(backoff(_failures), () => unawaited(flush()));
    }
  }

  void _last(Map<String, dynamic> r) {
    if (r['ok'] != true) return;
    unawaited(
      prefs.setString(
        nbServerLastKey,
        '${_stamp(now())} ${r['mode']}${r['day'] == null ? '' : ' ${r['day']}'}',
      ),
    );
  }

  /// App start / sign-in: what waited is sent; then the server's choice is
  /// read. Server on + phone off (new phone) -> the phone takes it; anything
  /// else different -> the phone's choice is sent (the phone is the truth).
  Future<void> start() async {
    await flush();
    if (pending() != null) return;
    final call = get();
    if (call == null) return;
    try {
      final r = await call();
      if (r['ok'] != true) return;
      _last(r);
      final phone = NbReminderPrefs.read(prefs);
      final mine = nbServerMode(phone, algiersDayKey(now()));
      final mode = '${r['mode']}';
      final day = r['day'] as String?;
      if (mode == mine.$1 && day == mine.$2) return;
      if (mine.$1 == 'off' && mode != 'off') {
        _applying = true;
        try {
          await applyToPhone(mode, day);
        } finally {
          _applying = false;
        }
      } else {
        await changed(phone);
      }
    } catch (_) {}
  }

  void dispose() => _retry?.cancel();
}
