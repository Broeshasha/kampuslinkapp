import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/auth/auth_controller.dart';
import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/connectivity/connectivity.dart';
import '../../core/logging/logger.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/channels/channel_screens.dart' show FLoad;
import '../../ui/fhemt/models.dart';
import '../../core/connectivity/net_health.dart';

/// The kl-home Worker (launch job 4): the student's home.json.
/// Our own domain only (founder 6 Dec, build 16: Home failed after startup;
/// one slow answer sent every later Home load to *.workers.dev first, often
/// unreachable from Algeria). No answer -> asked once more, same host.
const homeUrl = 'https://home.kampus-link.com/v1/home';

const homeCacheKey = 'home_json_cache';
const homeCacheAtKey = 'home_json_saved_at';

/// What Home shows: the feed (null = nothing yet), how it was loaded, and
/// when the shown copy was saved (offline chip).
class HomeData {
  const HomeData({this.feed, this.load = FLoad.loading, this.savedAt});
  final HomeFeed? feed;
  final FLoad load;
  final DateTime? savedAt;
}

typedef HomeFetch = Future<http.Response> Function(
  Uri url,
  Map<String, String> headers,
);

final homeFetchProvider = Provider<HomeFetch>(
  (ref) => (url, headers) async {
    final net = NetHealth.instance;
    // "connected but no data": the saved Home at once, no 30 s wait
    net.skipIfNoData();
    try {
      final r = await http
          .get(url, headers: headers)
          .timeout(const Duration(seconds: 15));
      net.reportSuccess();
      return r;
    } catch (e) {
      // one short probe of our servers decides: no data = no second try
      await net.reportFailure(e);
      net.skipIfNoData();
      // a slow phone at startup (app_config took 8.6 s on the V30): once more
      return net.guard(
        () => http.get(url, headers: headers).timeout(const Duration(seconds: 15)),
      );
    }
  },
);

/// The login token for the Worker (null = signed out).
final homeTokenProvider = Provider<String? Function()>(
  (ref) =>
      () => ref.read(authRepositoryProvider).session?.accessToken,
);

/// A refreshed login token after the Worker said 401 (expired token).
final homeFreshTokenProvider = Provider<Future<String?> Function()>(
  (ref) =>
      () => ref.read(authRepositoryProvider).freshAccessToken(),
);

/// A saved Home younger than this is not asked again on open (polish 9).
const homeFresh = Duration(minutes: 3);

/// Shows the last saved copy at once (offline too), then asks the Worker.
/// The Worker caches 15 min per student, so asking on every Home open costs
/// Supabase nothing extra.
class HomeController extends AsyncNotifier<HomeData> {
  HomeFetch get _fetch => ref.read(homeFetchProvider);

  HomeData _saved() {
    final prefs = ref.read(sharedPrefsProvider);
    try {
      final raw = prefs.getString(homeCacheKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is Map<String, dynamic>) {
        // shown at once while the refresh runs: NOT "offline" (C8)
        return HomeData(
          feed: HomeFeed.fromJson(v),
          load: FLoad.ready,
          savedAt: DateTime.tryParse(prefs.getString(homeCacheAtKey) ?? ''),
        );
      }
    } catch (_) {}
    return const HomeData(load: FLoad.loading);
  }

  @override
  Future<HomeData> build() async {
    ref.watch(authControllerProvider.select((a) => a.userId));
    // network back: a Home that could not load tries again by itself
    ref.listen<bool>(isOnlineProvider, (was, now) {
      final load = state.value?.load;
      if (was == false && now && (load == FLoad.offline || load == FLoad.error)) {
        unawaited(refresh(lang: _lang));
      }
    });
    final saved = _saved();
    // polish 9: a Home saved less than [homeFresh] ago is shown as it is
    // (tab switches, a quick return); pull-to-refresh / Try again still ask
    final at = saved.savedAt;
    final young = saved.feed != null && at != null && DateTime.now().difference(at).abs() < homeFresh;
    if (!young) unawaited(Future.microtask(() => refresh(lang: _lang)));
    return saved;
  }

  String _lang = 'ar';

  Future<void> refresh({String? lang}) async {
    if (lang != null) _lang = lang;
    // The first refresh starts inside build(): wait for build's own result
    // to land first, or a fast failure (no token, offline) is overwritten
    // by build's "loading" and Home shows skeletons forever.
    try {
      await future;
    } catch (_) {}
    try {
      // no login token yet (starting offline, backend not up): the saved
      // Home, never an endless loading state
      final token = ref.read(homeTokenProvider)();
      if (token == null) throw StateError('no token');
      final url = Uri.parse('$homeUrl?lang=$_lang');
      var r = await _fetch(url, {'authorization': 'Bearer $token'});
      if (r.statusCode == 401) {
        // the saved token had expired (app opened after a while): refresh it
        final fresh = await ref.read(homeFreshTokenProvider)();
        if (fresh != null) {
          r = await _fetch(url, {'authorization': 'Bearer $fresh'});
        }
      }
      if (r.statusCode != 200) throw StateError('home ${r.statusCode}');
      final body = utf8.decode(r.bodyBytes);
      final v = jsonDecode(body);
      if (v is! Map<String, dynamic>) throw const FormatException('home');
      final now = DateTime.now();
      final prefs = ref.read(sharedPrefsProvider);
      await prefs.setString(homeCacheKey, body);
      await prefs.setString(homeCacheAtKey, now.toIso8601String());
      if (ref.mounted) {
        state = AsyncData(
          HomeData(feed: HomeFeed.fromJson(v), load: FLoad.ready, savedAt: now),
        );
      }
    } catch (error) {
      // keep the saved copy. "Offline" ONLY when the phone has no network
      // (C8: one server failing is "couldn't refresh" + Try again).
      appLog.warn('home: refresh failed ($error)');
      final cur = state.value;
      if (ref.mounted) {
        final online = ref.read(isOnlineProvider);
        state = AsyncData(
          HomeData(
            feed: cur?.feed,
            load: online || cur?.feed == null ? FLoad.error : FLoad.offline,
            savedAt: cur?.savedAt,
          ),
        );
      }
    }
  }
}

final homeProvider = AsyncNotifierProvider<HomeController, HomeData>(
  HomeController.new,
);
