import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/models.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import '../providers.dart';
import '../../core/net/host_fallback.dart';

/// The counters Worker (reactions, polls, replies, reports): launch job 5.
/// Our domain first, workers.dev if it does not answer (host_fallback.dart).
const channelsWorkerUrl = 'https://channels.kampus-link.com';

/// How far back a feed shows (the CDN file also holds the next 30 days, so a
/// phone that goes offline still gets tomorrow's posts at their time).
const channelBackDays = 7;

typedef ChannelHttp =
    Future<http.Response> Function(
      String method,
      Uri url,
      Map<String, String> headers, [
      String? body,
    ]);

Future<http.Response> _http(
  String method,
  Uri url,
  Map<String, String> headers, [
  String? body,
]) => HostFallback.send(
  url,
  (u) => (method == 'POST'
          ? http.post(u, headers: headers, body: body)
          : http.get(u, headers: headers))
      .timeout(const Duration(seconds: 10)),
);

/// CDN files (channel list, feeds) kept on the phone, Worker counts, taps
/// queued while offline. Supabase is only used for join / leave / the bell.
class ChannelsRepository {
  ChannelsRepository({
    required this.prefs,
    required this.http,
    required this.token,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final SharedPreferences prefs;
  final ChannelHttp http;
  final String? Function() token;
  final DateTime Function() _now;

  static const _pendingKey = 'channels_pending_acts';
  static const _localKey = 'channels_local_acts';

  Future<Map<String, dynamic>?> _cdn(String path) async {
    final key = 'channels_cache:$path';
    try {
      final r = await http('GET', Uri.parse('$cdnBaseUrl$path'), const {});
      if (r.statusCode != 200) throw StateError('${r.statusCode}');
      final text = utf8.decode(r.bodyBytes);
      final v = jsonDecode(text);
      if (v is! Map<String, dynamic>) throw const FormatException('channels');
      await prefs.setString(key, text);
      return v;
    } catch (_) {
      final saved = prefs.getString(key);
      if (saved == null) return null;
      try {
        final v = jsonDecode(saved);
        return v is Map<String, dynamic> ? v : null;
      } catch (_) {
        return null;
      }
    }
  }

  /// The channel list ({id, kind, stream, subject, name, posts}).
  Future<List<Map<String, dynamic>>?> index() async {
    final d = await _cdn('v1/channels/index.json');
    return d == null ? null : asMaps(d['channels']);
  }

  /// The posts visible now (from 7 days ago up to now), oldest first.
  Future<List<Map<String, dynamic>>?> feed(String channel) async {
    final d = await _cdn('v1/channels/$channel/feed.json');
    if (d == null) return null;
    final now = _now();
    final from = now.subtract(const Duration(days: channelBackDays));
    final out = [
      for (final p in asMaps(d['posts']))
        if (parseTime(p['at']) case final at?)
          if (!at.isAfter(now) && at.isAfter(from)) p,
    ];
    out.sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
    return out;
  }

  Map<String, String> _auth() {
    final t = token();
    return {
      'content-type': 'application/json',
      if (t != null) 'authorization': 'Bearer $t',
    };
  }

  /// Worker counts for these posts; null = offline / signed out.
  Future<Map<String, dynamic>?> counts(String channel, List<String> posts) async {
    if (posts.isEmpty || token() == null) return null;
    try {
      final ids = posts.take(60).map(Uri.encodeComponent).join(',');
      final r = await http(
        'GET',
        Uri.parse('$channelsWorkerUrl/v1/counts?channel=$channel&posts=$ids'),
        _auth(),
      );
      if (r.statusCode != 200) return null;
      final v = jsonDecode(utf8.decode(r.bodyBytes));
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// This phone's own taps (shown at once, also offline).
  Map<String, dynamic> localActs() {
    try {
      final v = jsonDecode(prefs.getString(_localKey) ?? '{}');
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveLocal(String post, String action, Object? value) async {
    final all = localActs();
    final mine = Map<String, dynamic>.from(asMap(all[post]));
    if (action == 'reply') {
      mine['replies'] = {...?(mine['replies'] as List?), value}.toList();
    } else {
      mine[action] = value;
    }
    all[post] = mine;
    // keep only the recent ones
    if (all.length > 400) {
      for (final k in all.keys.take(all.length - 400).toList()) {
        all.remove(k);
      }
    }
    await prefs.setString(_localKey, jsonEncode(all));
  }

  List<Map<String, dynamic>> _pending() {
    try {
      return asMaps(jsonDecode(prefs.getString(_pendingKey) ?? '[]'));
    } catch (_) {
      return [];
    }
  }

  /// One tap: saved on the phone at once, sent now or later (offline).
  /// Returns the post's new counts when the Worker answered.
  Future<Map<String, dynamic>?> act(
    String channel,
    String post,
    String action, [
    Object? value,
  ]) async {
    await _saveLocal(post, action, value);
    final a = {'channel': channel, 'post': post, 'action': action, 'value': value};
    final r = await _send(a);
    if (r == null) {
      await prefs.setString(_pendingKey, jsonEncode([..._pending(), a]));
    }
    return r;
  }

  Future<Map<String, dynamic>?> _send(Map<String, dynamic> a) async {
    if (token() == null) return null;
    try {
      final r = await http(
        'POST',
        Uri.parse('$channelsWorkerUrl/v1/act'),
        _auth(),
        jsonEncode(a),
      );
      if (r.statusCode == 400) return const {}; // refused for good: never resend
      if (r.statusCode != 200) return null;
      final v = jsonDecode(utf8.decode(r.bodyBytes));
      return v is Map<String, dynamic> ? asMap(v['post']) : const {};
    } catch (_) {
      return null;
    }
  }

  /// Sends the taps made offline (in order); keeps what still fails.
  Future<void> flush() async {
    final left = <Map<String, dynamic>>[];
    for (final a in _pending()) {
      if (left.isNotEmpty || await _send(a) == null) left.add(a);
    }
    await prefs.setString(_pendingKey, jsonEncode(left));
  }
}

/// Merges the Worker's counts and this phone's own taps into the post json
/// the cards read (reactions, my_reaction, replies, my_choice, counts, hidden).
Map<String, dynamic> mergePost(
  Map<String, dynamic> post,
  Map<String, dynamic>? server,
  Map<String, dynamic>? local,
) {
  final out = {...post};
  final s = server ?? const <String, dynamic>{};
  final l = local ?? const <String, dynamic>{};
  final reactions = {...asMap(s['reactions'])};
  final serverMine = s['my_reaction'] as String?;
  final mine = l.containsKey('react') ? l['react'] as String? : serverMine;
  if (mine != serverMine) {
    // the tap is not counted by the server yet: show it as counted
    if (serverMine != null && reactions[serverMine] is int) {
      reactions[serverMine] = (reactions[serverMine] as int) - 1;
      if (reactions[serverMine] == 0) reactions.remove(serverMine);
    }
    if (mine != null) reactions[mine] = ((reactions[mine] as int?) ?? 0) + 1;
  }
  out['reactions'] = reactions;
  if (mine != null) out['my_reaction'] = mine;
  out['replies'] = asMap(s['replies']);
  final choice = s['my_choice'] ?? l['poll'];
  if (choice is int) out['my_choice'] = choice;
  if (s['poll_counts'] is List) out['counts'] = s['poll_counts'];
  if (s['hidden'] == true) out['hidden'] = true;
  return out;
}

final channelHttpProvider = Provider<ChannelHttp>((ref) => _http);

final channelsRepositoryProvider = Provider<ChannelsRepository>(
  (ref) => ChannelsRepository(
    prefs: ref.watch(sharedPrefsProvider),
    http: ref.watch(channelHttpProvider),
    token: () => ref.read(authRepositoryProvider).session?.accessToken,
  ),
);

// ---------------------------------------------------------------- my channels

const myChannelsKey = 'channels_mine';
const myChannelsPendingKey = 'channels_mine_pending';

/// channel id -> bell on. Saved on the phone at once; sent to Supabase (SQL
/// 103), retried later when offline.
class MyChannelsController extends Notifier<Map<String, bool>> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  Map<String, bool> build() {
    ref.watch(authControllerProvider.select((a) => a.userId));
    unawaited(Future.microtask(refresh));
    try {
      final v = jsonDecode(_prefs.getString(myChannelsKey) ?? '{}');
      return v is Map ? {for (final e in v.entries) '${e.key}': e.value == true} : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _save(Map<String, bool> m) async {
    state = m;
    await _prefs.setString(myChannelsKey, jsonEncode(m));
  }

  Map<String, dynamic> _pending() {
    try {
      final v = jsonDecode(_prefs.getString(myChannelsPendingKey) ?? '{}');
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _send(String channel, {bool? join, bool? push}) async {
    final api = ref.read(kampusApiProvider);
    try {
      if (api == null) throw StateError('offline');
      await api.setChannel(channel, join: join, push: push);
      final p = _pending()..remove(channel);
      await _prefs.setString(myChannelsPendingKey, jsonEncode(p));
    } catch (_) {
      final p = _pending()..[channel] = {'join': join, 'push': push};
      await _prefs.setString(myChannelsPendingKey, jsonEncode(p));
    }
  }

  /// Joining never turns the bell on.
  Future<void> join(String channel) async {
    await _save({...state, channel: false});
    await _send(channel, join: true);
  }

  Future<void> leave(String channel) async {
    await _save({...state}..remove(channel));
    await _send(channel, join: false);
  }

  Future<void> setPush(String channel, bool on) async {
    if (!state.containsKey(channel)) return;
    await _save({...state, channel: on});
    await _send(channel, join: true, push: on);
  }

  /// Sends what waited, then takes the server's list (other phones).
  Future<void> refresh() async {
    final api = ref.read(kampusApiProvider);
    if (api == null) return;
    for (final e in _pending().entries) {
      final v = asMap(e.value);
      await _send(e.key, join: v['join'] as bool?, push: v['push'] as bool?);
    }
    if (_pending().isNotEmpty) return; // still offline: keep the phone's list
    try {
      final rows = await api.getMyChannels();
      if (!ref.mounted) return;
      await _save({
        for (final r in rows)
          if (r['channel'] is String) r['channel'] as String: r['push'] == true,
      });
    } catch (_) {}
  }
}

final myChannelsProvider =
    NotifierProvider<MyChannelsController, Map<String, bool>>(
      MyChannelsController.new,
    );
