import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/auth/auth_controller.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../ui/fhemt/models.dart' show asMap, asMaps, parseTime;
import '../home/shelves/channel_unread.dart';
import '../providers.dart' show kampusApiProvider;
import '../remote/kampus_api.dart';
import '../sync/outbox_repository.dart' show outboxBackoff;

/// SQL 131 is not on the server yet (PostgREST: function not found).
bool readsNotDeployed(Object error) =>
    error is PostgrestException &&
    (error.code == 'PGRST202' ||
        error.code == '42883' ||
        error.message.contains('Could not find the function'));

/// Where the student stopped reading one channel: the newest post seen on
/// screen (its time + id). Only moves forward.
class ChannelMark {
  const ChannelMark(this.at, [this.post]);

  final DateTime at;
  final String? post;

  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    if (post != null) 'post': post,
  };

  static ChannelMark? fromJson(Object? v) {
    final m = asMap(v);
    final at = parseTime(m['at'] ?? m['read_at']);
    if (at == null) return null;
    final p = m['post'];
    return ChannelMark(at, p is String && p.isNotEmpty ? p : null);
  }

  /// [post] (time [postAt], id [postId]) is at or before this mark.
  bool covers(DateTime postAt, String postId) =>
      !postAt.isAfter(at) || postId == post;
}

/// The two SQL 131 calls (set_channel_reads / get_channel_reads).
abstract interface class ChannelReadsApi {
  Future<void> setReads(List<Map<String, dynamic>> reads);
  Future<List<Map<String, dynamic>>> getReads();
}

class _KampusReadsApi implements ChannelReadsApi {
  _KampusReadsApi(this.api);
  final KampusApi api;

  @override
  Future<void> setReads(List<Map<String, dynamic>> reads) =>
      api.setChannelReads(reads);

  @override
  Future<List<Map<String, dynamic>>> getReads() => api.getChannelReads();
}

/// The unread posts of a channel: posts in [posts] (any order) up to [now],
/// of the last 7 days, newer than [mark]. A channel never opened (no mark)
/// counts only the last [ChannelReadStore.firstLook] (not a wall of a week).
bool isUnreadPost(
  Map<String, dynamic> p,
  ChannelMark? mark,
  DateTime now,
) {
  final at = parseTime(p['at']);
  if (at == null || at.isAfter(now)) return false;
  if (mark == null) {
    return at.isAfter(now.subtract(ChannelReadStore.firstLook));
  }
  return !mark.covers(at, '${p['id']}');
}

/// Read position per channel (channels brief A2): on the phone first
/// (shared prefs, works offline), then synced to the server (SQL 131).
///
/// - [markRead] moves a channel's mark forward (never back), saves it and
///   puts it in a small outbox (one entry per channel: the newest wins).
/// - The outbox is sent in batches of at most 50 marks, a few seconds after
///   the last mark (debounced), and right away when the channel closes, the
///   app goes to the background, the network comes back or the student
///   signs in. Failures wait (outboxBackoff: 5 s, 30 s, 2 min, 10 min, 15).
/// - [pull] reads the server's marks (start, sign-in) and merges them:
///   the later mark wins, both ways (a mark the phone has ahead of the
///   server is queued again).
/// - Before SQL 131 runs on the server ("function not found") everything
///   stays on the phone; one quiet info line, a new try after 30 minutes.
class ChannelReadStore implements ChannelUnreadSource {
  ChannelReadStore(
    this.prefs, {
    ChannelReadsApi? Function()? api,
    DateTime Function()? now,
    this.onChange,
    this.debounce = const Duration(seconds: 3),
  }) : _api = api ?? (() => null),
       _now = now ?? DateTime.now {
    _migrate();
  }

  final SharedPreferences prefs;
  final ChannelReadsApi? Function() _api;
  final DateTime Function() _now;
  final Duration debounce;

  /// Called after every change of a mark (Home and badges redraw).
  void Function()? onChange;

  static const marksKey = 'channel_reads_v1';
  static const outboxKey = 'channel_reads_outbox';
  static const maxBatch = 50;
  static const firstLook = Duration(hours: 48);
  static const notDeployedWait = Duration(minutes: 30);

  Timer? _debounce, _retry;
  Future<void>? _flushing;
  int _failures = 0;
  DateTime? _notBefore;

  /// SQL 131 not on the server yet: no call before this time.
  DateTime? _missingUntil;
  bool _missingLogged = false;

  // ------------------------------------------------------------ local

  Map<String, ChannelMark> _read(String key) {
    try {
      final v = jsonDecode(prefs.getString(key) ?? '{}');
      if (v is! Map) return {};
      return {
        for (final e in v.entries)
          '${e.key}': ?ChannelMark.fromJson(e.value),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _write(String key, Map<String, ChannelMark> m) => prefs
      .setString(key, jsonEncode({for (final e in m.entries) e.key: e.value.toJson()}));

  /// Every channel's mark on this phone.
  Map<String, ChannelMark> marks() => _read(marksKey);

  /// Marks waiting to be sent to the server.
  Map<String, ChannelMark> outbox() => _read(outboxKey);

  ChannelMark? mark(String channel) => marks()[channel];

  /// The Home part-2 rule kept "last read" times under another key: taken
  /// once, so nothing read before this update shows as unread again.
  void _migrate() {
    final old = prefs.getString(LocalChannelUnreadSource.readKey);
    if (old == null) return;
    try {
      final v = jsonDecode(old);
      if (v is Map) {
        final m = marks();
        final box = outbox();
        for (final e in v.entries) {
          final at = DateTime.tryParse('${e.value}');
          final id = '${e.key}';
          if (at == null) continue;
          if (m[id] == null || at.isAfter(m[id]!.at)) {
            m[id] = ChannelMark(at);
            box[id] = m[id]!;
          }
        }
        unawaited(_write(marksKey, m));
        unawaited(_write(outboxKey, box));
      }
    } catch (_) {}
    unawaited(prefs.remove(LocalChannelUnreadSource.readKey));
  }

  /// Everything of [channel] up to [at] (post [post]) is read. Forward
  /// only: an older mark changes nothing (returns false).
  @override
  Future<bool> markRead(String channel, DateTime at, {String? post}) async {
    final m = marks();
    final old = m[channel];
    if (old != null && !at.isAfter(old.at)) return false;
    final mark = ChannelMark(at, post);
    m[channel] = mark;
    await _write(marksKey, m);
    final box = outbox()..[channel] = mark;
    await _write(outboxKey, box);
    onChange?.call();
    _debounce?.cancel();
    _debounce = Timer(debounce, () => unawaited(flush()));
    return true;
  }

  // ----------------------------------------------------------- unread

  @override
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang) {
    final all = marks();
    final now = _now();
    final out = <String, ChannelUnread>{};
    for (final id in ids) {
      final mark = all[id];
      var count = 0;
      DateTime? last;
      var preview = '';
      for (final p in LocalChannelUnreadSource.cachedPosts(prefs, id)) {
        final at = parseTime(p['at']);
        if (at == null || at.isAfter(now)) continue;
        if (at.isBefore(now.subtract(const Duration(days: 7))) &&
            p['pinned'] != true) {
          continue;
        }
        if (isUnreadPost(p, mark, now)) count++;
        if (last == null || at.isAfter(last)) {
          last = at;
          preview = LocalChannelUnreadSource.previewOf(p, lang);
        }
      }
      out[id] = ChannelUnread(
        count: count,
        lastAt: last,
        lastPreview: preview,
        lastOpened: mark?.at,
      );
    }
    return out;
  }

  /// A feed was saved again (new posts): counts may change.
  void feedChanged() => onChange?.call();

  // ------------------------------------------------------------- sync

  /// Sends the outbox (one pass at a time). [force]: skip the back-off
  /// wait (channel closed, app paused, network back, sign-in).
  Future<void> flush({bool force = false}) {
    if (force) {
      _notBefore = null;
      _debounce?.cancel();
    }
    return _flushing ??= _flush().whenComplete(() => _flushing = null);
  }

  bool get _serverMissing {
    final until = _missingUntil;
    return until != null && _now().isBefore(until);
  }

  Future<void> _flush() async {
    for (var round = 0; round < 20; round++) {
      final api = _api();
      if (api == null || _serverMissing) return; // kept for later
      final wait = _notBefore;
      if (wait != null && _now().isBefore(wait)) return;
      final box = outbox();
      if (box.isEmpty) return;
      final batch = box.entries.take(maxBatch).toList();
      try {
        await api.setReads([
          for (final e in batch)
            {
              'channel': e.key,
              'read_at': e.value.at.toUtc().toIso8601String(),
              if (e.value.post != null) 'post': e.value.post,
            },
        ]);
      } catch (error) {
        if (readsNotDeployed(error)) {
          _notDeployed();
        } else {
          _later();
        }
        return;
      }
      // a newer mark made meanwhile stays queued
      final now = outbox();
      for (final e in batch) {
        if (now[e.key]?.at == e.value.at) now.remove(e.key);
      }
      await _write(outboxKey, now);
      _failures = 0;
      _notBefore = null;
    }
  }

  void _notDeployed() {
    _missingUntil = _now().add(notDeployedWait);
    if (!_missingLogged) {
      _missingLogged = true;
      appLog.info('channel reads: not deployed yet (SQL 131), kept on the phone');
    }
  }

  void _later() {
    _failures++;
    final wait = outboxBackoff(_failures);
    _notBefore = _now().add(wait);
    _retry?.cancel();
    _retry = Timer(wait, () => unawaited(flush()));
  }

  /// Takes the server's marks (another phone, a reinstall): the later
  /// mark wins. Marks the phone has ahead of the server are queued again.
  Future<void> pull() async {
    final api = _api();
    if (api == null || _serverMissing) return;
    final List<Map<String, dynamic>> rows;
    try {
      rows = await api.getReads();
    } catch (error) {
      if (readsNotDeployed(error)) _notDeployed();
      return;
    }
    final m = marks();
    final box = outbox();
    final onServer = <String>{};
    var changed = false;
    for (final r in asMaps(rows)) {
      final id = r['channel'];
      final mark = ChannelMark.fromJson(r);
      if (id is! String || mark == null) continue;
      onServer.add(id);
      final mine = m[id];
      if (mine == null || mark.at.isAfter(mine.at)) {
        m[id] = mark;
        if (box[id] != null && !box[id]!.at.isAfter(mark.at)) box.remove(id);
        changed = true;
      } else if (mine.at.isAfter(mark.at)) {
        box[id] = mine;
      }
    }
    for (final e in m.entries) {
      if (!onServer.contains(e.key)) box[e.key] = e.value;
    }
    await _write(marksKey, m);
    await _write(outboxKey, box);
    if (changed) onChange?.call();
    if (box.isNotEmpty) unawaited(flush(force: true));
  }

  void dispose() {
    _debounce?.cancel();
    _retry?.cancel();
  }
}

/// The read-position store of the app (bumps its number on every change:
/// Home, the channels list and the badges watch it).
class ChannelReadsController extends Notifier<int> {
  late ChannelReadStore store;

  @override
  int build() {
    store = ChannelReadStore(
      ref.watch(sharedPrefsProvider),
      api: () {
        final api = ref.read(kampusApiProvider);
        if (api == null || ref.read(authControllerProvider).userId == null) {
          return null;
        }
        return _KampusReadsApi(api);
      },
      onChange: () {
        if (ref.mounted) state++;
      },
    );
    ref.listen(kampusApiProvider, (prev, next) {
      if (prev == null && next != null) unawaited(_sync());
    });
    ref.listen(authControllerProvider.select((a) => a.userId), (prev, next) {
      if (next != null && prev != next) unawaited(_sync());
    });
    ref.listen<bool>(isOnlineProvider, (prev, next) {
      if (prev == false && next) unawaited(store.flush(force: true));
    });
    ref.onDispose(store.dispose);
    unawaited(Future.microtask(_sync));
    return 0;
  }

  Future<void> _sync() async {
    await store.flush(force: true);
    if (!ref.mounted) return;
    await store.pull();
  }
}

final channelReadsProvider = NotifierProvider<ChannelReadsController, int>(
  ChannelReadsController.new,
);

/// The store itself (read it; watch [channelReadsProvider] to redraw).
final channelReadStoreProvider = Provider<ChannelReadStore>((ref) {
  ref.watch(channelReadsProvider);
  return ref.read(channelReadsProvider.notifier).store;
});
