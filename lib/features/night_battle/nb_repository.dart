import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/content/content_source.dart' show cdnBaseUrl;
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../ui/fhemt/models.dart' show asMap;
import 'nb_models.dart';
import 'nb_socket.dart';
import '../../core/net/host_fallback.dart';

/// kl-live (Cloudflare Worker): live game, report, replay.
/// Our domain first, workers.dev if it does not answer (host_fallback.dart).
const nbLiveBase = 'https://live.kampus-link.com';

typedef NbGet = Future<http.Response> Function(Uri url, Map<String, String> headers);

Future<http.Response> _get(Uri url, Map<String, String> headers) =>
    HostFallback.send(url, (u) => http.get(u, headers: headers).timeout(const Duration(seconds: 12)));

class NbException implements Exception {
  const NbException(this.code);

  /// offline, auth, not_ready, not_ended, replay_over, not_found, server
  final String code;

  @override
  String toString() => 'NbException($code)';
}

class NbRepository {
  NbRepository({required this.get, required this.prefs, required this.token, required this.now});

  final NbGet get;
  final SharedPreferences prefs;
  final String? Function() token;
  final DateTime Function() now;

  static const _cachePrefix = 'nb_cache:';

  /// A public CDN JSON (v1/nb/...). 404 -> {} (not built = no game). Network
  /// error -> the last copy on this phone, or null.
  Future<Map<String, dynamic>?> _cdn(String path) async {
    final key = '$_cachePrefix$path';
    try {
      final r = await get(Uri.parse('$cdnBaseUrl$path'), const {});
      if (r.statusCode == 404) return const {};
      if (r.statusCode != 200) throw const NbException('server');
      final body = utf8.decode(r.bodyBytes);
      final doc = asMap(jsonDecode(body));
      await prefs.setString(key, body);
      return doc;
    } catch (_) {
      final saved = prefs.getString(key);
      if (saved == null) return null;
      try {
        return asMap(jsonDecode(saved));
      } catch (_) {
        return null;
      }
    }
  }

  /// Tonight's game (and yesterday's replay) for [stream].
  Future<NbTonight> tonight(String stream) async {
    final t = now();
    final today = algiersDay(t);
    final yesterday = algiersDay(t.subtract(const Duration(days: 1)));
    final results = await Future.wait([
      _cdn('v1/nb/schedule.json'),
      _cdn('v1/nb/$today.json'),
      _cdn('v1/nb/$yesterday.json'),
    ]);
    _dropOldCopies({today, yesterday});
    final schedule = results[0];
    if (schedule == null) {
      return NbTonight(status: NbStatus.offline, day: today);
    }
    return decideTonight(
      now: t,
      stream: stream,
      enabled: schedule['enabled'] == true,
      today: results[1] == null ? null : NbDay.fromJson(results[1]!),
      yesterday: results[2] == null ? null : NbDay.fromJson(results[2]!),
    );
  }

  void _dropOldCopies(Set<String> keep) {
    for (final k in prefs.getKeys().where((k) => k.startsWith('${_cachePrefix}v1/nb/20'))) {
      if (!keep.any((d) => k.endsWith('$d.json'))) unawaited(prefs.remove(k));
    }
  }

  Future<Map<String, dynamic>> _live(String path) async {
    final t = token();
    if (t == null) throw const NbException('auth');
    final http.Response r;
    try {
      r = await get(Uri.parse('$nbLiveBase$path'), {'authorization': 'Bearer $t'});
    } catch (_) {
      throw const NbException('offline');
    }
    Map<String, dynamic> body = const {};
    try {
      body = asMap(jsonDecode(utf8.decode(r.bodyBytes)));
    } catch (_) {}
    if (r.statusCode == 200) return body;
    if (r.statusCode == 401) throw const NbException('auth');
    throw NbException('${body['error'] ?? 'server'}');
  }

  /// My report after the game (missed questions with their solution).
  Future<NbReport> report(String gameId) async =>
      NbReport.fromJson(await _live('/live/$gameId/report'));

  /// Yesterday's questions for the labelled replay (after the game only).
  Future<NbReplay> replay(String gameId) async =>
      NbReplay.fromJson(await _live('/live/$gameId/replay'));
}

final nbNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);
final nbGetProvider = Provider<NbGet>((ref) => _get);
final nbConnectProvider = Provider<NbConnect>((ref) => ioConnect);

final nbRepositoryProvider = Provider<NbRepository>(
  (ref) => NbRepository(
    get: ref.watch(nbGetProvider),
    prefs: ref.watch(sharedPrefsProvider),
    token: () => ref.read(authRepositoryProvider).session?.accessToken,
    now: ref.watch(nbNowProvider),
  ),
);

/// The signed-in user's id (the WebSocket's ?u=; the token proves it).
final nbUserIdProvider = Provider<String?>((ref) => ref.watch(authControllerProvider).userId);

/// Tonight's state for the student's stream; null = not a bac student.
final nbTonightProvider = FutureProvider<NbTonight?>((ref) async {
  final stream = ref.watch(bacStreamProvider);
  if (stream == null) return null;
  return ref.watch(nbRepositoryProvider).tonight(stream);
});
