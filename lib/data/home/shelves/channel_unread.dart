import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../../ui/fhemt/models.dart' show asMaps, parseTime, pickText;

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

/// Where unread counts come from. Today: [LocalChannelUnreadSource] (the
/// channel feeds cached on the phone + a "last read" time per channel). The
/// channels job (CHANNELS_WA_BRIEF A2/B7) replaces it with the per-channel
/// read position (local store + server sync, SQL 131) by overriding
/// [channelUnreadSourceProvider]; Home and the ranker do not change.
abstract interface class ChannelUnreadSource {
  /// Unread state of each channel in [ids] (unknown channels: count 0).
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang);

  /// The student opened [id] (from Home): everything up to [at] is read.
  Future<void> markRead(String id, DateTime at);
}

/// Simple local rule: posts in the cached feed newer than the locally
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
      for (final p in _posts(id)) {
        final at = parseTime(p['at']);
        if (at == null || at.isAfter(now)) continue;
        if (at.isAfter(since)) count++;
        if (last == null || at.isAfter(last)) {
          last = at;
          preview = _preview(p, lang);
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

  List<Map<String, dynamic>> _posts(String id) {
    try {
      final v = jsonDecode(prefs.getString(feedKey(id)) ?? '{}');
      return v is Map ? asMaps(v['posts']) : const [];
    } catch (_) {
      return const [];
    }
  }

  /// First line of the post's text (whatever field the post type uses).
  static String _preview(Map<String, dynamic> p, String lang) {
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
  Future<void> markRead(String id, DateTime at) async {
    final m = _marks();
    final old = DateTime.tryParse(m[id] ?? '');
    if (old != null && !at.isAfter(old)) return; // forward only
    m[id] = at.toIso8601String();
    await prefs.setString(readKey, jsonEncode(m));
  }
}

final channelUnreadSourceProvider = Provider<ChannelUnreadSource>(
  (ref) => LocalChannelUnreadSource(ref.watch(sharedPrefsProvider)),
);
