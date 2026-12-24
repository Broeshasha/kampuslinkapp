import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../ui/fhemt/models.dart' show asMaps, parseTime, pickText;
import '../../channels/channel_reads.dart';

/// One channel's unread state for the Home "Your channels" shelf.
class ChannelUnread {
  const ChannelUnread({
    required this.count,
    this.lastPreview = '',
    this.lastAt,
    this.lastOpened,
  });

  /// Real number of posts newer than the read mark (0 = all read).
  final int count;

  /// One line of the newest post (empty = not known).
  final String lastPreview;
  final DateTime? lastAt;
  final DateTime? lastOpened;
}

/// Where unread counts come from: the per-channel read position
/// ([ChannelReadStore]: phone first, synced with SQL 131) over the channel
/// feeds cached on the phone. Home, the channels list and the badges all
/// read [channelUnreadSourceProvider]; a test or a later "brain" overrides
/// it without touching the screens.
abstract interface class ChannelUnreadSource {
  /// Unread state of each channel in [ids] (unknown channels: count 0).
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang);

  /// Everything of [id] up to [at] (post [post]) was seen on screen.
  /// Forward only.
  Future<void> markRead(String id, DateTime at, {String? post});
}

/// Home part 2's simple local rule (kept for tests; the app uses
/// [ChannelReadStore]): posts in the cached feed newer than the locally
/// saved "last read" time. A channel never opened counts only posts of the
/// last [firstLook] (not a whole week as a wall of unread). Posts in the
/// future (scheduled) never count.
class LocalChannelUnreadSource implements ChannelUnreadSource {
  LocalChannelUnreadSource(this.prefs, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SharedPreferences prefs;
  final DateTime Function() _now;

  static const readKey = 'home_channel_last_read';
  static const firstLook = Duration(hours: 48);

  /// The feed file the channels repository keeps (ChannelsRepository._cdn).
  static String feedKey(String id) => 'channels_cache:v1/channels/$id/feed.json';

  Map<String, String> _marks() {
    try {
      final v = jsonDecode(prefs.getString(readKey) ?? '{}');
      return v is Map ? {for (final e in v.entries) '${e.key}': '${e.value}'} : {};
    } catch (_) {
      return {};
    }
  }

  @override
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang) {
    final marks = _marks();
    final now = _now();
    final out = <String, ChannelUnread>{};
    for (final id in ids) {
      final opened = DateTime.tryParse(marks[id] ?? '');
      final since = opened ?? now.subtract(firstLook);
      var count = 0;
      DateTime? last;
      var preview = '';
      for (final p in cachedPosts(prefs, id)) {
        final at = parseTime(p['at']);
        if (at == null || at.isAfter(now)) continue;
        if (at.isAfter(since)) count++;
        if (last == null || at.isAfter(last)) {
          last = at;
          preview = previewOf(p, lang);
        }
      }
      out[id] = ChannelUnread(
        count: count,
        lastAt: last,
        lastPreview: preview,
        lastOpened: opened,
      );
    }
    return out;
  }

  /// The last feeds read: Home asks at every redraw and a feed is 50-80 KB of
  /// JSON (weak phones stuttered). Same saved text = same posts.
  static final _read = <String, (String, List<Map<String, dynamic>>)>{};

  /// The posts of [id]'s feed file as saved on the phone (any time).
  static List<Map<String, dynamic>> cachedPosts(
    SharedPreferences prefs,
    String id,
  ) {
    try {
      final raw = prefs.getString(feedKey(id)) ?? '{}';
      final seen = _read[id];
      if (seen != null && seen.$1 == raw) return seen.$2;
      final v = jsonDecode(raw);
      final posts = v is Map ? asMaps(v['posts']) : const <Map<String, dynamic>>[];
      if (_read.length >= 12) _read.clear();
      _read[id] = (raw, posts);
      return posts;
    } catch (_) {
      return const [];
    }
  }

  /// First line of the post's text (whatever field the post type uses).
  static String previewOf(Map<String, dynamic> p, String lang) {
    for (final k in ['title', 'concept', 'question', 'text']) {
      final t = pickText(p[k], lang).trim();
      if (t.isNotEmpty) {
        final line = t.split('\n').first;
        return line.length > 90 ? '${line.substring(0, 90)}…' : line;
      }
    }
    return '';
  }

  @override
  Future<void> markRead(String id, DateTime at, {String? post}) async {
    final m = _marks();
    final old = DateTime.tryParse(m[id] ?? '');
    if (old != null && !at.isAfter(old)) return; // forward only
    m[id] = at.toIso8601String();
    await prefs.setString(readKey, jsonEncode(m));
  }
}

/// A new object on every change of a read mark (so what watches it
/// redraws); reads go to the one [ChannelReadStore].
final channelUnreadSourceProvider = Provider<ChannelUnreadSource>((ref) {
  final version = ref.watch(channelReadsProvider);
  return _Snapshot(ref.read(channelReadsProvider.notifier).store, version);
});

class _Snapshot implements ChannelUnreadSource {
  _Snapshot(this.store, this.version);
  final ChannelReadStore store;
  final int version;

  @override
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang) =>
      store.unread(ids, lang);

  @override
  Future<void> markRead(String id, DateTime at, {String? post}) =>
      store.markRead(id, at, post: post);
}
