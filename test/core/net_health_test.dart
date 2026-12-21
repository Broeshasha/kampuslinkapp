import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/connectivity/net_health.dart';
import 'package:kampuslink/core/errors/app_failure.dart';
import 'package:kampuslink/core/errors/failure_mapper.dart';

/// Polish pack item 1: "connected but no data" (Wi-Fi without internet,
/// mobile data with a 0 balance) must show the offline strip and skip long
/// waits; data coming back must end it.
void main() {
  late NetHealth net;
  late int probes;
  late bool serversAnswer;

  setUp(() {
    probes = 0;
    serversAnswer = false;
    net = NetHealth(recheckEvery: const Duration(milliseconds: 50));
    net.probe = () async {
      probes++;
      return serversAnswer;
    };
    NetHealth.instance = net;
  });

  tearDown(() {
    net.reset();
    NetHealth.instance = NetHealth();
  });

  test('Wi-Fi without internet: a timeout + no server answers = no data', () async {
    await net.reportFailure(TimeoutException('home'));
    expect(net.isNoData, isTrue);
    expect(probes, 1);
  });

  test('0 balance: a socket error + no server answers = no data', () async {
    await net.reportFailure(const SocketException('Connection refused'));
    expect(net.isNoData, isTrue);
  });

  test('one server slow but others answer: NOT offline', () async {
    serversAnswer = true;
    await net.reportFailure(TimeoutException('home'));
    expect(net.isNoData, isFalse);
  });

  test('a 404 or a bad file never counts as no data (no probe)', () async {
    await net.reportFailure(const FormatException('bad json'));
    await net.reportFailure(StateError('home 404'));
    expect(probes, 0);
    expect(net.isNoData, isFalse);
  });

  test('many failures at once: one probe only', () async {
    await Future.wait([
      for (var i = 0; i < 5; i++) net.reportFailure(TimeoutException('x')),
    ]);
    expect(probes, 1);
  });

  test('while no data: requests with a saved copy are skipped at once', () async {
    await net.reportFailure(TimeoutException('x'));
    var asked = false;
    await expectLater(
      net.guard(() async {
        net.skipIfNoData();
        asked = true;
        return 1;
      }),
      throwsA(isA<NoDataSkip>()),
    );
    expect(asked, isFalse);
    expect(net.timeout(const Duration(seconds: 15)), const Duration(seconds: 4));
  });

  test('data back (bundle topped up): the 30 s re-check ends it', () async {
    await net.reportFailure(TimeoutException('x'));
    expect(net.isNoData, isTrue);
    serversAnswer = true;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(net.isNoData, isFalse);
    final after = probes;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(probes, after); // no more probes once fine
  });

  test('a request that works ends it at once', () async {
    await net.reportFailure(TimeoutException('x'));
    await net.guard(() async => 'ok');
    expect(net.isNoData, isFalse);
  });

  test('resume re-check, and the phone saying "no network" hands over', () async {
    await net.reportFailure(TimeoutException('x'));
    serversAnswer = true;
    await net.recheck();
    expect(net.isNoData, isFalse);
    serversAnswer = false;
    await net.reportFailure(TimeoutException('x'));
    net.phoneOffline();
    expect(net.isNoData, isFalse); // the normal offline rule decides now
  });

  test('every Supabase/network error through mapError reports it', () async {
    expect(mapError(TimeoutException('rpc')), isA<OfflineFailure>());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(net.isNoData, isTrue);
    expect(mapError(const NoDataSkip()), isA<OfflineFailure>());
  });

  test('isOnlineProvider is false while no data (grey strip), true after', () async {
    final c = ProviderContainer(overrides: [
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
    ]);
    addTearDown(c.dispose);
    c.listen(isOnlineProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(c.read(isOnlineProvider), isTrue);
    await net.reportFailure(TimeoutException('x'));
    expect(c.read(isOnlineProvider), isFalse);
    net.reportSuccess();
    expect(c.read(isOnlineProvider), isTrue);
  });
}
