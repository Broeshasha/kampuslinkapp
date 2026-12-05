import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart' show FLoad;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> make(
    HomeFetch fetch, {
    Map<String, Object> saved = const {},
  }) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        homeFetchProvider.overrideWithValue(fetch),
        homeTokenProvider.overrideWithValue(() => 'tok'),
      ],
    );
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
}
