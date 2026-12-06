import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';

/// C8 (6 Dec, build 16): Home said "Offline" while online.
void main() {
  test('phone says connected -> online, no server asked', () async {
    var asked = 0;
    final online = await decideOnline(true, () async {
      asked++;
      return false;
    });
    expect(online, isTrue);
    expect(asked, 0);
  });

  test('phone says no network but one of our servers answers -> online', () async {
    expect(await decideOnline(false, () async => true), isTrue);
  });

  test('phone says no network and none of our servers answers -> offline', () async {
    expect(await decideOnline(false, () async => false), isFalse);
    expect(await decideOnline(false, () async => throw Exception('x')), isFalse);
  });

  test('probe: ONE server failing is still online', () async {
    final ok = await probeOurHosts(
      urls: [
        Uri.parse('https://files.kampus-link.com/a'),
        Uri.parse('https://home.kampus-link.com/'),
      ],
      head: (u) async => u.host.startsWith('files')
          ? throw Exception('down')
          : http.Response('', 404), // any answer counts
    );
    expect(ok, isTrue);
  });

  test('probe: all fail (or time out) -> false', () async {
    final ok = await probeOurHosts(
      urls: [
        Uri.parse('https://files.kampus-link.com/a'),
        Uri.parse('https://home.kampus-link.com/'),
      ],
      head: (u) => u.host.startsWith('files')
          ? Future<http.Response>.error(Exception('down'))
          : Completer<http.Response>().future,
      timeout: const Duration(milliseconds: 50),
    );
    expect(ok, isFalse);
  });

  test('probe hosts: our own domains only, never workers.dev', () {
    final urls = onlineProbeUrls();
    expect(urls, isNotEmpty);
    for (final u in urls) {
      expect(u.host, isNot(contains('workers.dev')));
      expect(
        u.host.endsWith('kampus-link.com') || u.host.endsWith('supabase.co'),
        isTrue,
      );
    }
  });
}
