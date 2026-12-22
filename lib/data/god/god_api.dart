import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../content/content_source.dart' show cdnBaseUrl;
import '../providers.dart' show kampusApiProvider;
import 'god_values.dart';

/// FHEMT EAGLE EYE data (SQL 184/186, founder only). The SERVER decides who
/// is admin (profiles.is_admin): every god_* function refuses anybody else
/// with "not_admin". No key in the app. Totals only, "<10" for small groups.
typedef GodRpc = Future<Map<String, dynamic>> Function(String name, [Map<String, dynamic>? params]);

/// The server said "not_admin" (a student, or signed out).
class GodNotAdmin implements Exception {
  const GodNotAdmin();
  @override
  String toString() => 'not_admin';
}

class GodApi {
  GodApi(this._rpc);

  final GodRpc _rpc;

  Future<Map<String, dynamic>> _call(String name, [Map<String, dynamic>? p]) async {
    try {
      return await _rpc(name, p);
    } catch (e) {
      if ('$e'.contains('not_admin')) throw const GodNotAdmin();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> today() => _call('god_today');
  Future<Map<String, dynamic>> days({int days = 90}) => _call('god_days', {'p_days': days});
  Future<Map<String, dynamic>> system() => _call('god_system');
  Future<Map<String, dynamic>> switches() => _call('god_switches');
  Future<Map<String, dynamic>> refresh() => _call('god_refresh');

  Future<Map<String, dynamic>> setSwitch(String key, Object? value, {String? confirm}) =>
      _call('god_set_switch', {'p_key': key, 'p_value': value, 'p_confirm': confirm});

  // Phase 1.5 (SQL 188): the build-in-public journey + the decision log
  Future<Map<String, dynamic>> journeyAdmin() => _call('god_journey_admin');

  /// [what]: enabled | key | founder_chat_id | start | `tick:<item id>`
  Future<Map<String, dynamic>> journeySet(String what, Object? value) =>
      _call('god_journey_set', {'p_what': what, 'p_value': value});

  /// [threshold] null with an [id] = remove.
  Future<Map<String, dynamic>> milestoneSave({int? id, String? metric, int? threshold, String? title}) =>
      _call('god_milestone_save', {'p_id': id, 'p_metric': metric, 'p_threshold': threshold, 'p_title': title});

  /// p = {id?, question, options[], choice?, why?, metric?, outcome?, public?}
  Future<Map<String, dynamic>> decisionSave(Map<String, dynamic> p) => _call('god_decision_save', {'p': p});

  Future<Map<String, dynamic>> setPlayInstalls(DateTime monday, int n) =>
      _call('god_set_manual', {'p_key': 'play_installs:${isoDay(monday)}', 'p_value': n});
}

final godApiProvider = Provider<GodApi?>((ref) {
  final api = ref.watch(kampusApiProvider);
  return api == null ? null : GodApi(api.notifRpc);
});

// ------------------------------------------------------------------ the public CDN facts

typedef GetJson = Future<Object?> Function(Uri url);

Future<Object?> _httpJson(Uri url) async {
  final r = await http.get(url).timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) return null;
  return jsonDecode(utf8.decode(r.bodyBytes));
}

const telegramStateUrl = 'https://raw.githubusercontent.com/Broeshasha/kampuslinkapp/telegram-state/sent.json';

/// Reads the small public status files (no keys, no student data). Every
/// file on its own: one missing file never hides the others. Nothing at all
/// readable = [CdnFacts.readOk] false (offline).
Future<CdnFacts> readCdnFacts({GetJson get = _httpJson, DateTime? now}) async {
  final bust = 't=${(now ?? DateTime.now()).millisecondsSinceEpoch ~/ 60000}';
  Uri cdn(String path) => Uri.parse('$cdnBaseUrl$path?$bust');
  var any = false;
  Future<Object?> safe(Uri u) async {
    try {
      final v = await get(u);
      any = true;
      return v;
    } catch (_) {
      return null;
    }
  }

  final results = await Future.wait([
    safe(cdn('v1/autopilot/heartbeat.json')),
    safe(cdn('v1/autopilot/check.json')),
    safe(cdn('v1/nb/index.json')),
    safe(cdn('v2/video/config.json')),
    safe(Uri.parse('$telegramStateUrl?$bust')),
  ]);
  final check = results[1] is Map ? (results[1] as Map).cast<String, dynamic>() : null;
  final streams = check?['streams'] is List && (check!['streams'] as List).isNotEmpty
      ? [for (final s in check['streams'] as List) '$s']
      : const ['se', 'm'];
  final ix = <String, Map<String, dynamic>?>{};
  for (final s in streams) {
    final v = await safe(cdn('v1/daily5/$s/index.json'));
    ix[s] = v is Map ? v.cast<String, dynamic>() : null;
  }
  final hb = results[0];
  final vid = results[3];
  return CdnFacts(
    readOk: any,
    heartbeatAt: hb is Map ? DateTime.tryParse('${hb['at'] ?? ''}') : null,
    check: check,
    nbIndex: results[2],
    videos: vid is Map ? '${vid['videos'] ?? '?'}' : null,
    telegram: results[4] is Map ? (results[4] as Map).cast<String, dynamic>() : null,
    daily5Indexes: ix,
  );
}

// ------------------------------------------------------------------ offline copies

/// One loaded section: the numbers + when they were fetched. [stale] = the
/// network failed and this is the last saved copy (the card shows its date).
class GodLoad<T> {
  const GodLoad(this.data, this.at, {this.stale = false});

  final T data;
  final DateTime at;
  final bool stale;
}

/// The last numbers of each section, saved on this phone (founder only), so
/// the dashboard opens offline with dates.
class GodCache {
  GodCache(this._prefs);

  final SharedPreferences _prefs;
  static const _p = 'god_cache_v1_';
  static const adminSeenKey = 'god_admin_seen_v1';

  bool get adminSeen => _prefs.getBool(adminSeenKey) ?? false;
  Future<void> setAdminSeen(bool v) => _prefs.setBool(adminSeenKey, v);

  GodLoad<Map<String, dynamic>>? read(String section) {
    final raw = _prefs.getString('$_p$section');
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.tryParse('${j['at']}');
      final d = j['data'];
      if (at == null || d is! Map) return null;
      return GodLoad(d.cast<String, dynamic>(), at);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String section, Map<String, dynamic> data, DateTime at) =>
      _prefs.setString('$_p$section', jsonEncode({'at': at.toIso8601String(), 'data': data}));

  /// Forget everything (a student signs in on this phone: never show them the numbers).
  Future<void> clear() async {
    for (final k in _prefs.getKeys().where((k) => k.startsWith(_p)).toList()) {
      await _prefs.remove(k);
    }
    await _prefs.remove(adminSeenKey);
  }
}

final godCacheProvider = Provider<GodCache>((ref) => GodCache(ref.watch(sharedPrefsProvider)));

/// Network first; a copy younger than [fresh] is used without a call
/// (god_today: 5 minutes). Network error -> the saved copy, marked stale.
/// "not_admin" -> the saved copies are wiped and the error goes up.
Future<GodLoad<Map<String, dynamic>>> godLoad(
  GodCache cache,
  String section,
  Future<Map<String, dynamic>> Function() fetch, {
  Duration fresh = Duration.zero,
  bool force = false,
  DateTime Function() clock = DateTime.now,
}) async {
  final saved = cache.read(section);
  if (!force && saved != null && clock().difference(saved.at) < fresh) return saved;
  try {
    final data = await fetch().timeout(const Duration(seconds: 15));
    if (data['ok'] != true) throw StateError('${data['error'] ?? 'bad answer'}');
    final at = clock();
    await cache.write(section, data, at);
    await cache.setAdminSeen(true);
    return GodLoad(data, at);
  } on GodNotAdmin {
    await cache.clear();
    rethrow;
  } catch (_) {
    if (saved != null) return GodLoad(saved.data, saved.at, stale: true);
    rethrow;
  }
}

/// Pull-to-refresh / "Try again" skip the 5-minute copy once.
class GodForce extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final godForceProvider = NotifierProvider<GodForce, int>(GodForce.new);

Future<GodLoad<Map<String, dynamic>>> _load(
  Ref ref,
  String section,
  Future<Map<String, dynamic>> Function(GodApi api) f, {
  Duration fresh = Duration.zero,
}) async {
  final force = ref.watch(godForceProvider) > 0;
  final cache = ref.watch(godCacheProvider);
  final api = ref.watch(godApiProvider);
  return godLoad(cache, section, () async {
    if (api == null) throw StateError('offline');
    return f(api);
  }, fresh: fresh, force: force);
}

final godTodayProvider = FutureProvider<GodLoad<Map<String, dynamic>>>(
  (ref) => _load(ref, 'today', (a) => a.today(), fresh: const Duration(minutes: 5)),
);
final godDaysProvider = FutureProvider<GodLoad<Map<String, dynamic>>>((ref) => _load(ref, 'days', (a) => a.days()));
final godSystemProvider = FutureProvider<GodLoad<Map<String, dynamic>>>((ref) => _load(ref, 'system', (a) => a.system()));
final godSwitchesProvider = FutureProvider<GodLoad<Map<String, dynamic>>>(
  (ref) => _load(ref, 'switches', (a) => a.switches()),
);

/// The CDN files: no cache needed (tiny, public); offline -> readOk false.
final godCdnProvider = FutureProvider<CdnFacts>((ref) async {
  ref.watch(godForceProvider);
  return readCdnFacts();
});

final godJourneyProvider = FutureProvider<GodLoad<Map<String, dynamic>>>(
  (ref) => _load(ref, 'journey', (a) => a.journeyAdmin()),
);
