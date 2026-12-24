import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connectivity/connectivity.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/logging/logger.dart';
import 'notif_push.dart';

/// The 5 switches + "Pause all for 1 week" + the study time, stored on the
/// SERVER (kl_notif_prefs, SQL 151 get/set_notif_prefs). Each switch = one
/// Android channel (notif_channels.dart). Turning one off never touches
/// another and never removes the push token.
@immutable
class NotifPrefs {
  const NotifPrefs({
    this.study = true,
    this.channels = true,
    this.nb = true,
    this.challenges = true,
    this.announcements = true,
    this.pausedUntil,
    this.studyTime,
  });

  final bool study, channels, nb, challenges, announcements;

  /// "Pause all for 1 week" ends then (tests from the founder still arrive).
  final DateTime? pausedUntil;

  /// "HH:MM" chosen by the student; null = smart default (server).
  final String? studyTime;

  static const switches = ['study', 'channels', 'nb', 'challenges', 'announcements'];

  bool get(String key) => switch (key) {
    'study' => study,
    'channels' => channels,
    'nb' => nb,
    'challenges' => challenges,
    'announcements' => announcements,
    _ => true,
  };

  bool pausedAt(DateTime now) => pausedUntil != null && pausedUntil!.isAfter(now);

  /// From get_notif_prefs / set_notif_prefs (missing = default).
  factory NotifPrefs.fromJson(Map<String, dynamic> j) => NotifPrefs(
    study: j['study'] != false,
    channels: j['channels'] != false,
    nb: j['nb'] != false,
    challenges: j['challenges'] != false,
    announcements: j['announcements'] != false,
    pausedUntil: j['paused'] == false ? null : DateTime.tryParse('${j['paused_until'] ?? ''}'),
    studyTime: j['study_time'] is String ? j['study_time'] as String : null,
  );

  Map<String, dynamic> toJson() => {
    'study': study,
    'channels': channels,
    'nb': nb,
    'challenges': challenges,
    'announcements': announcements,
    'paused_until': pausedUntil?.toUtc().toIso8601String(),
    'study_time': studyTime,
  };

  /// This state with a set_notif_prefs patch applied (the optimistic view).
  NotifPrefs apply(Map<String, dynamic> patch, DateTime now) {
    bool b(String k, bool v) => patch[k] is bool ? patch[k] as bool : v;
    final pause = patch['pause_week'];
    return NotifPrefs(
      study: b('study', study),
      channels: b('channels', channels),
      nb: b('nb', nb),
      challenges: b('challenges', challenges),
      announcements: b('announcements', announcements),
      pausedUntil: pause == true
          ? now.add(const Duration(days: 7))
          : pause == false
          ? null
          : pausedUntil,
      studyTime: patch.containsKey('study_time') ? patch['study_time'] as String? : studyTime,
    );
  }
}

const notifPrefsCacheKey = 'notif_v2_prefs_v1';
const notifPrefsPatchKey = 'notif_v2_prefs_patch_v1';
final _hm = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$');

/// Optimistic: the screen changes at once; the change waits on the phone
/// (offline queue in the prefs) until set_notif_prefs says ok.
class NotifPrefsController extends Notifier<NotifPrefs> {
  Future<void>? _flushing;

  @override
  NotifPrefs build() {
    final prefs = ref.read(sharedPrefsProvider);
    var s = const NotifPrefs();
    try {
      final c = prefs.getString(notifPrefsCacheKey);
      if (c != null) s = NotifPrefs.fromJson(jsonDecode(c) as Map<String, dynamic>);
    } catch (_) {}
    return s.apply(_patch(), DateTime.now());
  }

  Map<String, dynamic> _patch() {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(ref.read(sharedPrefsProvider).getString(notifPrefsPatchKey) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  bool get hasPending => _patch().isNotEmpty;

  Future<void> _change(Map<String, dynamic> change) async {
    final prefs = ref.read(sharedPrefsProvider);
    final patch = {..._patch(), ...change};
    await prefs.setString(notifPrefsPatchKey, jsonEncode(patch));
    state = state.apply(change, DateTime.now());
    unawaited(flush());
  }

  /// One switch (study | channels | nb | challenges | announcements).
  Future<void> setSwitch(String key, bool on) async {
    if (!NotifPrefs.switches.contains(key)) return;
    await _change({key: on});
  }

  Future<void> pauseWeek(bool on) => _change({'pause_week': on});

  /// "HH:MM" or null (smart default).
  Future<void> setStudyTime(String? hm) async {
    if (hm != null && !_hm.hasMatch(hm)) return;
    await _change({'study_time': hm});
  }

  /// Sends the waiting change, then reads the server's truth.
  Future<void> refresh() async {
    await flush();
    // a flush started while offline may still have been on its way (the
    // call above then only joined it): one fresh try now
    if (!ref.mounted) return;
    if (hasPending) await flush();
    try {
      if (!ref.mounted || hasPending) return;
      final api = _api();
      if (api == null) return;
      final r = await api.getPrefs();
      if (ref.mounted && r['ok'] == true && !hasPending) _take(r);
    } catch (_) {}
  }

  NotifApi? _api() => ref.mounted && ref.read(isOnlineProvider) ? ref.read(notifApiProvider) : null;

  void _take(Map<String, dynamic> r) {
    final s = NotifPrefs.fromJson(r);
    unawaited(ref.read(sharedPrefsProvider).setString(notifPrefsCacheKey, jsonEncode(s.toJson())));
    state = s.apply(_patch(), DateTime.now());
  }

  Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    try {
      // not while a provider is being built (see syncNotifToken)
      await Future<void>.value();
      if (ref.mounted) await _sendPatch();
    } catch (e, st) {
      appLog.error(e, st, reason: 'notif prefs flush');
    }
  }

  Future<void> _sendPatch() async {
    final api = _api();
    final sent = _patch();
    if (api == null || sent.isEmpty) return;
    Map<String, dynamic> r;
    try {
      r = await api.setPrefs(sent);
    } catch (_) {
      return; // offline: the change waits
    }
    if (!ref.mounted) return;
    final prefs = ref.read(sharedPrefsProvider);
    if (r['ok'] != true && r['error'] == 'signed_out') return;
    // ok, or refused for good (bad_key / bad_value): this patch is done;
    // a change made while it was on the way stays queued
    final now = _patch();
    final left = {
      for (final e in now.entries)
        if (!sent.containsKey(e.key) || jsonEncode(sent[e.key]) != jsonEncode(e.value)) e.key: e.value,
    };
    if (left.isEmpty) {
      await prefs.remove(notifPrefsPatchKey);
    } else {
      await prefs.setString(notifPrefsPatchKey, jsonEncode(left));
    }
    if (r['ok'] == true) {
      _take(r);
    } else {
      appLog.warn('notif prefs refused: ${r['error']}');
    }
    if (left.isNotEmpty) await _sendPatch();
  }
}

final notifPrefsProvider = NotifierProvider<NotifPrefsController, NotifPrefs>(
  NotifPrefsController.new,
);
