import 'package:shared_preferences/shared_preferences.dart';

/// ANR fix (Crashlytics builds 15/16): on Android every cancel() and
/// zonedSchedule() of flutter_local_notifications reads AND rewrites the
/// whole list of scheduled notifications (Gson + a synchronous prefs write)
/// on the main thread. Cancelling and re-scheduling everything at each plan
/// (12 study slots + the Night Battle ones, several times per start) froze
/// slow phones.
///
/// The app keeps its own small record of what it scheduled (id, time and a
/// signature of the texts) and only calls the plugin for what changed:
///  - same id, same time, same texts -> no call;
///  - new or changed -> one zonedSchedule (the same id replaces the old one,
///    both in the plugin's list and in Android's AlarmManager: no cancel);
///  - in the record but no longer wanted, still in the future -> one cancel;
///  - in the record, time passed -> dropped from the record, never
///    cancelled (it already rang; a cancel would remove it from the tray).

/// One notification wanted on the phone.
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.at,
    required this.sig,
  });

  final int id;
  final DateTime at;

  /// Everything else that is shown (title, body, payload, channel...): any
  /// change means the notification is scheduled again.
  final String sig;

  @override
  bool operator ==(Object other) =>
      other is PlannedNotification &&
      other.id == id &&
      other.at.isAtSameMomentAs(at) &&
      other.sig == sig;

  @override
  int get hashCode => Object.hash(id, at.millisecondsSinceEpoch, sig);

  @override
  String toString() => 'Planned($id, ${at.toIso8601String()}, $sig)';
}

typedef NotificationDiff = ({
  List<int> cancel,
  List<PlannedNotification> schedule,
});

/// What to change so that the phone has exactly [want] ([have] = our record;
/// null = no record yet, e.g. the first start after an update: [legacyIds]
/// may still be scheduled by the old code, so the ones not wanted are
/// cancelled once).
NotificationDiff diffNotifications({
  required Map<int, PlannedNotification>? have,
  required List<PlannedNotification> want,
  required DateTime now,
  Iterable<int> legacyIds = const [],
}) {
  final wanted = {for (final w in want) w.id: w};
  final cancel = <int>[];
  final schedule = <PlannedNotification>[];
  if (have == null) {
    for (final id in legacyIds) {
      if (!wanted.containsKey(id)) cancel.add(id);
    }
    schedule.addAll(wanted.values);
    return (cancel: cancel, schedule: schedule);
  }
  for (final h in have.values) {
    if (!wanted.containsKey(h.id) && h.at.isAfter(now)) cancel.add(h.id);
  }
  for (final w in wanted.values) {
    if (have[w.id] != w) schedule.add(w);
  }
  return (cancel: cancel, schedule: schedule);
}

/// FNV-1a 32 bits as 8 hex characters: a short signature that is the same
/// in every run (String.hashCode is not promised to be).
String shortHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Our record of the scheduled notifications of one kind, in
/// SharedPreferences: "id|atMs|sig" lines.
class NotificationLedger {
  NotificationLedger(this.prefs, this.key);

  final SharedPreferences prefs;
  final String key;

  /// null = never written on this phone.
  Map<int, PlannedNotification>? read() {
    final raw = prefs.getStringList(key);
    if (raw == null) return null;
    final out = <int, PlannedNotification>{};
    for (final line in raw) {
      final p = line.split('|');
      if (p.length < 3) continue;
      final id = int.tryParse(p[0]);
      final ms = int.tryParse(p[1]);
      if (id == null || ms == null) continue;
      out[id] = PlannedNotification(
        id: id,
        at: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        sig: p.sublist(2).join('|'),
      );
    }
    return out;
  }

  Future<void> write(Iterable<PlannedNotification> list) =>
      prefs.setStringList(key, [
        for (final e in list) '${e.id}|${e.at.millisecondsSinceEpoch}|${e.sig}',
      ]);

  /// Applies [want]: calls [cancel] / [schedule] only for what changed, then
  /// records [want]. A failed schedule is left out of the record (tried
  /// again at the next plan). Returns the number of plugin calls.
  Future<int> sync({
    required List<PlannedNotification> want,
    required DateTime now,
    required Future<void> Function(int id) cancel,
    required Future<void> Function(PlannedNotification p) schedule,
    Iterable<int> legacyIds = const [],
  }) async {
    final diff = diffNotifications(
      have: read(),
      want: want,
      now: now,
      legacyIds: legacyIds,
    );
    var calls = 0;
    for (final id in diff.cancel) {
      calls++;
      try {
        await cancel(id);
      } catch (_) {}
    }
    final failed = <int>{};
    for (final p in diff.schedule) {
      calls++;
      try {
        await schedule(p);
      } catch (_) {
        failed.add(p.id);
      }
    }
    await write([
      for (final w in want)
        if (!failed.contains(w.id)) w,
    ]);
    if (failed.isNotEmpty) {
      // surfaced to the caller like before (guard / logs); the rest is saved
      throw StateError('notifications not scheduled: ${failed.join(',')}');
    }
    return calls;
  }
}
