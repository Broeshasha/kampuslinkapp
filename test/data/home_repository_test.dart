import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart' show FLoad;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> make(
    HomeFetch fetch, {
    Map<String, Object> saved = const {},
    bool online = true,
    Future<String?> Function()? fresh,
  }) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        homeFetchProvider.overrideWithValue(fetch),
        homeTokenProvider.overrideWithValue(() => 'tok'),
        homeFreshTokenProvider.overrideWithValue(fresh ?? () async => null),
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
      ],
    );
    // the phone's network answer is known before Home loads
    c.listen(isOnlineProvider, (_, _) {});
    await c.read(connectivityProvider.future);
    return c;
  }

  final body = jsonEncode({
    'v': 1,
    'new_student': true,
    'spotlight': [
      {'id': 'first_match', 'type': 'first_match'},
    ],
    'shelves': [
      {
        'id': 'banner',
        'type': 'banner',
        'data': {'days_left': 180},
      },
      {'id': 'x', 'type': 'unknown_future_type'},
    ],
  });

  test(
    'home.json from the Worker: kept on the phone, unknown shelves skipped',
    () async {
      final sent = <Map<String, String>>[];
      final c = await make((url, h) async {
        sent.add(h);
        return http.Response(body, 200);
      });
      await c.read(homeProvider.future);
      await c.read(homeProvider.notifier).refresh(lang: 'fr');
      final d = c.read(homeProvider).value!;
      expect(d.load, FLoad.ready);
      expect(d.feed!.newStudent, isTrue);
      expect(d.feed!.shelves.map((s) => s.type), ['banner']);
      expect(sent.last['authorization'], 'Bearer tok');
      final prefs = c.read(sharedPrefsProvider);
      expect(prefs.getString(homeCacheKey), body);
      c.dispose();
    },
  );

  test('offline: the last saved Home, marked offline; nothing saved -> error state', () async {
    var c = await make(
      (url, h) async => throw Exception('no network'),
      saved: {homeCacheKey: body, homeCacheAtKey: '2026-12-15T10:00:00.000'},
      online: false,
    );
    final first = await c.read(homeProvider.future);
    expect(first.feed!.spotlight, hasLength(1));
    await c.read(homeProvider.notifier).refresh();
    expect(c.read(homeProvider).value!.load, FLoad.offline);
    expect(c.read(homeProvider).value!.feed, isNotNull);
    c.dispose();

    c = await make((url, h) async => http.Response('{}', 503));
    await c.read(homeProvider.future);
    await c.read(homeProvider.notifier).refresh();
    expect(c.read(homeProvider).value!.load, FLoad.error);
    c.dispose();
  });

  test('no login token: not stuck loading', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        homeFetchProvider.overrideWithValue(
          (u, h) async => http.Response('{}', 200),
        ),
        homeTokenProvider.overrideWithValue(() => null),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
      ],
    );
    addTearDown(c.dispose);
    await c.read(homeProvider.future);
    await c.read(homeProvider.notifier).refresh();
    expect(c.read(homeProvider).value!.load, FLoad.error);
  });
  test('opening Home with no token: the first refresh ends in error, never loading forever', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        homeFetchProvider.overrideWithValue(
          (u, h) async => throw Exception('offline'),
        ),
        homeTokenProvider.overrideWithValue(() => null),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(homeProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(homeProvider.future);
    // only the refresh that build() starts, as on the phone
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.read(homeProvider).value!.load, FLoad.error);
  });

  test('C8: the saved Home shown at start is NOT marked offline', () async {
    final c = await make(
      (url, h) => Completer<http.Response>().future, // still loading
      saved: {homeCacheKey: body, homeCacheAtKey: '2026-12-15T10:00:00.000'},
    );
    addTearDown(c.dispose);
    final first = await c.read(homeProvider.future);
    expect(first.feed, isNotNull);
    expect(first.load, FLoad.ready);
  });

  test('C8: online + our server fails -> "couldn\'t refresh", never offline', () async {
    final c = await make(
      (url, h) async => throw Exception('timeout'),
      saved: {homeCacheKey: body, homeCacheAtKey: '2026-12-15T10:00:00.000'},
    );
    addTearDown(c.dispose);
    await c.read(homeProvider.future);
    await c.read(homeProvider.notifier).refresh();
    final d = c.read(homeProvider).value!;
    expect(d.load, FLoad.error);
    expect(d.feed, isNotNull, reason: 'the saved copy stays on screen');
  });

  test('C9: expired token (401) -> token refreshed, Home loads', () async {
    final auths = <String?>[];
    final c = await make(
      (url, h) async {
        auths.add(h['authorization']);
        return h['authorization'] == 'Bearer new'
            ? http.Response(body, 200)
            : http.Response('{"error":"signed_out"}', 401);
      },
      fresh: () async => 'new',
    );
    addTearDown(c.dispose);
    await c.read(homeProvider.future);
    await c.read(homeProvider.notifier).refresh();
    expect(c.read(homeProvider).value!.load, FLoad.ready);
    expect(auths, containsAllInOrder(['Bearer tok', 'Bearer new']));
  });

  test('C9: Home calls only our own domain (no workers.dev)', () async {
    final hosts = <String>[];
    final c = await make((url, h) async {
      hosts.add(url.host);
      return http.Response(body, 200);
    });
    addTearDown(c.dispose);
    await c.read(homeProvider.future);
    await c.read(homeProvider.notifier).refresh();
    expect(hosts.toSet(), {'home.kampus-link.com'});
  });

  test('polish 9: a Home saved < 3 min ago is not asked again on open; older is', () async {
    var calls = 0;
    Future<http.Response> fetch(Uri u, Map<String, String> h) async {
      calls++;
      return http.Response(body, 200);
    }

    final young = await make(fetch, saved: {
      homeCacheKey: body,
      homeCacheAtKey: DateTime.now().subtract(const Duration(minutes: 1)).toIso8601String(),
    });
    addTearDown(young.dispose);
    await young.read(homeProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 0);
    await young.read(homeProvider.notifier).refresh(); // pull-to-refresh still asks
    expect(calls, 1);

    calls = 0;
    final old = await make(fetch, saved: {
      homeCacheKey: body,
      homeCacheAtKey: DateTime.now().subtract(const Duration(minutes: 10)).toIso8601String(),
    });
    addTearDown(old.dispose);
    await old.read(homeProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 1);
  });
}
