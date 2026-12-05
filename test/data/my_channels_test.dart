import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_auth.dart';

/// The server side of SQL 103, in memory: set_channel / get_my_channels.
class _FakeApi implements KampusApi {
  final server = <String, bool>{}; // channel -> push (joined only)
  final calls = <String>[];
  bool offline = false;

  /// set_channel waits for this (a slow network) when not null.
  Completer<void>? slowSet;

  /// get_my_channels answers with the server list as it was when the call
  /// STARTED (what a real request sees), after this completes.
  Completer<void>? slowGet;

  @override
  Future<Map<String, dynamic>> setChannel(
    String channel, {
    bool? join,
    bool? push,
  }) async {
    if (offline) throw const SocketException('offline');
    calls.add('set $channel $join $push');
    if (slowSet != null) await slowSet!.future;
    if (join == false) {
      server.remove(channel);
    } else {
      server[channel] = push ?? server[channel] ?? false;
    }
    return {'channel': channel, 'joined': join != false};
  }

  @override
  Future<List<Map<String, dynamic>>> getMyChannels() async {
    if (offline) throw const SocketException('offline');
    calls.add('get');
    final snapshot = {...server};
    if (slowGet != null) await slowGet!.future;
    return [
      for (final e in snapshot.entries) {'channel': e.key, 'push': e.value},
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late SharedPreferences prefs;
  late _FakeApi api;
  late FakeAuthGateway auth;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = _FakeApi();
    auth = FakeAuthGateway(const AuthView.user('guest-1', isGuest: true));
  });

  ProviderContainer make({StreamController<bool>? online}) {
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(auth),
        kampusApiProvider.overrideWithValue(api),
        connectivityProvider.overrideWith(
          (ref) => online?.stream ?? Stream.value(true),
        ),
      ],
    );
    c.listen(myChannelsProvider, (_, _) {});
    addTearDown(c.dispose);
    return c;
  }

  test(
    'REAL CAUSE: joins made while the first server read is in flight are '
    'not wiped by its (older) answer',
    () async {
      // Onboarding: the controller is first built by the join itself; its
      // build() starts refresh() -> get_my_channels (sees an empty list).
      api.slowGet = Completer<void>();
      final c = make();
      final mine = c.read(myChannelsProvider.notifier);
      await mine.join('se-physics');
      await mine.join('se-maths');
      expect(c.read(myChannelsProvider).keys, containsAll(['se-physics', 'se-maths']));
      api.slowGet!.complete(); // the old, empty answer arrives last
      await _settle();
      expect(
        c.read(myChannelsProvider).keys,
        containsAll(['se-physics', 'se-maths']),
        reason: 'the server answer was older than the taps',
      );
      expect(api.server.keys, containsAll(['se-physics', 'se-maths']));
    },
  );

  test('offline join: on the phone at once, sent once when back, survives restart', () async {
    api.offline = true;
    final online = StreamController<bool>.broadcast();
    var c = make(online: online);
    online.add(false);
    await _settle();
    final mine = c.read(myChannelsProvider.notifier);
    await mine.join('se-physics');
    await mine.join('se-physics'); // double tap: still one join
    expect(c.read(myChannelsProvider).keys, ['se-physics']);
    expect(api.server, isEmpty);

    // the app is closed and opened again, still offline
    c.dispose();
    c = make(online: online);
    online.add(false);
    await _settle();
    expect(c.read(myChannelsProvider).keys, ['se-physics']);
    expect(c.read(myChannelsProvider.notifier).hasPending, isTrue);

    // network back
    api.offline = false;
    online.add(true);
    await _settle();
    expect(api.server.keys, ['se-physics']);
    expect(api.calls.where((x) => x.startsWith('set')), ['set se-physics true null']);
    expect(c.read(myChannelsProvider).keys, ['se-physics']);
    expect(prefs.getString(myChannelsPendingKey), anyOf(isNull, '{}'));
  });

  test('no account yet: kept, then sent as soon as the account exists', () async {
    auth = FakeAuthGateway(AuthView.signedOut);
    final c = make();
    c.listen(authControllerProvider, (_, _) {});
    await c.read(myChannelsProvider.notifier).join('m-maths');
    await _settle();
    expect(api.calls.where((x) => x.startsWith('set')), isEmpty);
    expect(c.read(myChannelsProvider).keys, ['m-maths']);

    auth.emit(const AuthView.user('guest-2', isGuest: true));
    await _settle();
    expect(api.server.keys, ['m-maths']);
    expect(c.read(myChannelsProvider).keys, ['m-maths']);
  });

  test('server refused for a while: retried later with back-off, not lost', () async {
    api.offline = true;
    final c = make();
    await c.read(myChannelsProvider.notifier).join('se-svt');
    await _settle();
    api.offline = false;
    // a sync pass (resume / timer / network back) sends what waited
    await c.read(myChannelsProvider.notifier).flush(force: true);
    expect(api.server.keys, ['se-svt']);
  });

  test('a leave tapped while the join is being sent is not dropped', () async {
    api.slowSet = Completer<void>();
    final c = make();
    await _settle();
    final mine = c.read(myChannelsProvider.notifier);
    final joining = mine.join('se-physics');
    await _settle();
    final leaving = mine.leave('se-physics');
    api.slowSet!.complete();
    await joining;
    await leaving;
    await mine.flush(force: true);
    await _settle();
    expect(c.read(myChannelsProvider), isEmpty);
    expect(api.server, isEmpty);
  });
}
