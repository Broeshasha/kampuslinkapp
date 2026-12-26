import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/db/app_database.dart';

/// A failed brain file download is asked again; only a real 404 is "nothing"
/// for the rest of the day.
void main() {
  const path = 'v2/brain/math/ladder.json';
  late AppDatabase db;
  late DateTime now;
  late int day;
  late int calls;
  late FutureOr<http.Response> Function() answer;

  BrainCdn cdn() => BrainCdn(
    db,
    today: () => day,
    now: () => now,
    fetch: (_) async {
      calls++;
      return answer();
    },
  );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 26, 10);
    day = 100;
    calls = 0;
    answer = () => http.Response('{"v":1}', 200);
  });
  tearDown(() => db.close());

  test('no network, then the file: found without a restart', () async {
    final c = cdn();
    answer = () => throw Exception('offline');
    expect(await c.json(path), isNull);
    // the same screen asks many times: no second wait right away
    expect(await c.json(path), isNull);
    expect(calls, 1);
    now = now.add(BrainCdn.retryAfter);
    answer = () => http.Response('{"v":1}', 200);
    expect(await c.json(path), {'v': 1});
    expect(await c.json(path), {'v': 1});
    expect(calls, 2);
  });

  test('server error or a broken file: not stored, asked again', () async {
    for (final bad in [
      () => http.Response('oops', 500),
      () => http.Response('<html>', 200),
      () => http.Response('[]', 200),
    ]) {
      answer = bad;
      expect(await cdn().json(path), isNull);
    }
    answer = () => http.Response('{"v":1}', 200);
    expect(await cdn().json(path), {'v': 1}); // same day, after a restart
    expect(calls, 4);
  });

  test('a failure keeps the copy of an older day', () async {
    await cdn().json(path);
    day++;
    answer = () => http.Response('', 503);
    final c = cdn();
    expect(await c.json(path), {'v': 1});
    now = now.add(BrainCdn.retryAfter);
    answer = () => http.Response('{"v":2}', 200);
    expect(await c.json(path), {'v': 2});
  });

  test('404: nothing for the day (also after a restart), asked the next day', () async {
    final c = cdn();
    answer = () => http.Response('', 404);
    expect(await c.json(path), isNull);
    now = now.add(const Duration(hours: 2));
    expect(await c.json(path), isNull);
    expect(await cdn().json(path), isNull);
    expect(calls, 1);
    day++;
    answer = () => http.Response('{"v":1}', 200);
    expect(await c.json(path), {'v': 1});
    expect(calls, 2);
  });
}
