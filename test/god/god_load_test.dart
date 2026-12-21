import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/god/app_seen.dart';
import 'package:kampuslink/data/god/god_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late GodCache cache;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cache = GodCache(await SharedPreferences.getInstance());
  });

  group('offline copies', () {
    test('network ok -> saved with its time; admin remembered', () async {
      final t = DateTime(2026, 12, 21, 10);
      final l = await godLoad(cache, 'today', () async => {'ok': true, 'n': 1}, clock: () => t);
      expect(l.stale, isFalse);
      expect(cache.read('today')!.at, t);
      expect(cache.adminSeen, isTrue);
    });

    test('offline -> the last saved numbers with their date', () async {
      final t = DateTime(2026, 12, 20, 9);
      await godLoad(cache, 'days', () async => {'ok': true, 'n': 5}, clock: () => t);
      final l = await godLoad(cache, 'days', () async => throw Exception('offline'));
      expect(l.stale, isTrue);
      expect(l.at, t);
      expect(l.data['n'], 5);
    });

    test('offline with nothing saved -> the error (the card offers Try again)', () async {
      expect(godLoad(cache, 'system', () async => throw Exception('offline')), throwsException);
    });

    test('5-minute copy: no call inside the window, a call after it or when forced', () async {
      var calls = 0;
      var now = DateTime(2026, 12, 21, 10);
      Future<Map<String, dynamic>> f() async => {'ok': true, 'c': ++calls};
      await godLoad(cache, 'today', f, fresh: const Duration(minutes: 5), clock: () => now);
      now = now.add(const Duration(minutes: 4));
      await godLoad(cache, 'today', f, fresh: const Duration(minutes: 5), clock: () => now);
      expect(calls, 1);
      await godLoad(cache, 'today', f, fresh: const Duration(minutes: 5), clock: () => now, force: true);
      expect(calls, 2);
      now = now.add(const Duration(minutes: 6));
      await godLoad(cache, 'today', f, fresh: const Duration(minutes: 5), clock: () => now);
      expect(calls, 3);
    });

    test('"not_admin" wipes every saved copy', () async {
      await godLoad(cache, 'days', () async => {'ok': true});
      await expectLater(godLoad(cache, 'days', () async => throw const GodNotAdmin()), throwsA(isA<GodNotAdmin>()));
      expect(cache.read('days'), isNull);
      expect(cache.adminSeen, isFalse);
    });

    test('GodApi turns the server error into GodNotAdmin', () async {
      final api = GodApi((n, [p]) async => throw Exception('PostgrestException(message: not_admin, code: 42501)'));
      expect(api.today(), throwsA(isA<GodNotAdmin>()));
    });

    test('the switch call sends key, value and YES', () async {
      Map<String, dynamic>? sent;
      final api = GodApi((n, [p]) async {
        sent = {'name': n, ...?p};
        return {'ok': true};
      });
      await api.setSwitch('brain_mode', 'off', confirm: 'YES');
      expect(sent, {'name': 'god_set_switch', 'p_key': 'brain_mode', 'p_value': 'off', 'p_confirm': 'YES'});
      await api.setPlayInstalls(DateTime.utc(2026, 12, 21), 40);
      expect(sent!['p_key'], 'play_installs:2026-12-21');
    });
  });

  group('app_seen counters', () {
    setUp(() => AppSeen.clock = () => DateTime.utc(2026, 12, 21, 9));
    tearDown(() => AppSeen.clock = DateTime.now);

    test('only whitelisted counters, capped at 999', () async {
      await AppSeen.bump('plan_start');
      await AppSeen.bump('plan_start');
      await AppSeen.bump('username'); // not a counter
      await AppSeen.bump('reels', 5000);
      final p = await SharedPreferences.getInstance();
      expect(AppSeen.todayCounts(p), {'plan_start': 2, 'reels': 999});
    });

    test('a new Algiers day starts at zero', () async {
      await AppSeen.bump('solid');
      AppSeen.clock = () => DateTime.utc(2026, 12, 21, 23, 30); // 00:30 in Algiers
      final p = await SharedPreferences.getInstance();
      expect(AppSeen.todayCounts(p), isEmpty);
    });

    test('sent once a day; again only after a change and 30 minutes', () async {
      final p = await SharedPreferences.getInstance();
      final calls = <Map<String, dynamic>>[];
      Future<Object?> rpc(String n, Map<String, dynamic> params) async {
        calls.add({'n': n, ...params});
        return {'ok': true};
      }

      expect(await AppSeen.maybeSend(p, rpc, 21), isTrue);
      expect(calls.single, {'n': 'app_seen', 'p_build': 21, 'p_flags': <String, int>{}});
      expect(await AppSeen.maybeSend(p, rpc, 21), isFalse); // nothing new
      await AppSeen.bump('plan_done');
      expect(await AppSeen.maybeSend(p, rpc, 21), isFalse); // changed, but < 30 min
      AppSeen.clock = () => DateTime.utc(2026, 12, 21, 9, 31);
      expect(await AppSeen.maybeSend(p, rpc, 21), isTrue);
      expect(calls.last['p_flags'], {'plan_done': 1});
    });

    test('no build or a server error: nothing breaks', () async {
      final p = await SharedPreferences.getInstance();
      expect(await AppSeen.maybeSend(p, (n, q) async => {'ok': true}, null), isFalse);
      expect(await AppSeen.maybeSend(p, (n, q) async => throw Exception('404'), 21), isFalse);
      expect(AppSeen.due(p), isTrue);
    });
  });
}
