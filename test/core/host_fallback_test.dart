import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/net/host_fallback.dart';

void main() {
  setUp(HostFallback.reset);

  final live = Uri.parse('https://live.kampus-link.com/live/next?stream=se');

  test('our domain first; it answers -> no retry', () async {
    final tried = <String>[];
    final r = await HostFallback.send(live, (u) async {
      tried.add(u.host);
      return 200;
    });
    expect(r, 200);
    expect(tried, ['live.kampus-link.com']);
  });

  test('no answer -> workers.dev once, then workers.dev first for this run', () async {
    final tried = <String>[];
    Future<int> call(Uri u) async {
      tried.add(u.host);
      if (u.host == 'live.kampus-link.com') throw const SocketException('blocked');
      return 200;
    }

    expect(await HostFallback.send(live, call), 200);
    expect(await HostFallback.send(live, call), 200);
    expect(tried, [
      'live.kampus-link.com',
      'kl-live.chidafarai06.workers.dev',
      'kl-live.chidafarai06.workers.dev',
    ]);
    // path and query kept
    expect(HostFallback.current(live).toString(),
        'https://kl-live.chidafarai06.workers.dev/live/next?stream=se');
  });

  test('workers.dev fails later -> back to our domain', () async {
    HostFallback.failed(live);
    final tried = <String>[];
    await HostFallback.send(live, (u) async {
      tried.add(u.host);
      if (u.host.endsWith('workers.dev')) throw const SocketException('x');
      return 200;
    });
    expect(tried, ['kl-live.chidafarai06.workers.dev', 'live.kampus-link.com']);
    expect(HostFallback.current(live).host, 'live.kampus-link.com');
  });

  test('both fail -> the error reaches the caller (offline)', () async {
    await expectLater(
      HostFallback.send(live, (u) async => throw const SocketException('x')),
      throwsA(isA<SocketException>()),
    );
    // 6 Dec: never stuck on workers.dev after both were silent
    expect(HostFallback.current(live).host, 'live.kampus-link.com');
  });

  test('Home has no workers.dev fallback (own domain only, 6 Dec)', () {
    expect(hostFallbacks.containsKey('home.kampus-link.com'), isFalse);
  });

  test('other hosts are never changed', () async {
    final cdn = Uri.parse('https://files.kampus-link.com/v1/nb/index.json');
    final tried = <String>[];
    await expectLater(
      HostFallback.send(cdn, (u) async {
        tried.add(u.host);
        throw const SocketException('x');
      }),
      throwsA(isA<SocketException>()),
    );
    expect(tried, ['files.kampus-link.com']);
  });

  test('every custom domain has its workers.dev twin', () {
    expect(hostFallbacks.keys, hasLength(5)); // live, channels, challenge, push, media
    for (final e in hostFallbacks.entries) {
      expect(e.key, endsWith('.kampus-link.com'));
      expect(e.value, endsWith('.chidafarai06.workers.dev'));
      expect(e.key, isNot('files.kampus-link.com'));
    }
  });
}
