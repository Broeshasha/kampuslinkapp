import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/channels/channel_reads.dart';
import 'package:kampuslink/data/home/shelves/channel_unread.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// SQL 131 in memory: forward-only rows, max 50 per call.
class _FakeReads implements ChannelReadsApi {
  final server = <String, Map<String, dynamic>>{};
  final calls = <int>[];
  Object? fail; // thrown by every call while set
  int gets = 0;

  @override
  Future<void> setReads(List<Map<String, dynamic>> reads) async {
    if (fail != null) throw fail!;
    if (reads.length > 50) throw StateError('too_many_reads');
    calls.add(reads.length);
    for (final r in reads) {
      final old = server[r['channel']];
      final at = DateTime.parse(r['read_at'] as String);
      if (old == null || at.isAfter(DateTime.parse(old['read_at'] as String))) {
        server[r['channel'] as String] = {...r};
      }
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getReads() async {
    gets++;
    if (fail != null) throw fail!;
    return [for (final v in server.values) {...v}];
  }
}

const _missing = PostgrestException(
  message: 'Could not find the function public.set_channel_reads(p_reads)',
  code: 'PGRST202',
);

void main() {
  final noon = DateTime.utc(2026, 12, 8, 12);
  late SharedPreferences prefs;
  late _FakeReads api;
  late DateTime now;
  var changes = 0;
  final made = <ChannelReadStore>[];

  ChannelReadStore make({bool signedIn = true, Duration? debounce}) {
    final s = ChannelReadStore(
      prefs,
      api: () => signedIn ? api : null,
      now: () => now,
      onChange: () => changes++,
      debounce: debounce ?? const Duration(hours: 1),
    );
    made.add(s);
    return s;
  }

  tearDown(() {
    for (final s in made) {
      s.dispose();
    }
    made.clear();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = _FakeReads();
    now = noon;
    changes = 0;
  });

  test('marks move forward only and are saved on the phone', () async {
    final s = make(signedIn: false);
    expect(await s.markRead('a', noon, post: 'p2'), isTrue);
    expect(await s.markRead('a', noon.subtract(const Duration(hours: 1))), isFalse);
    expect(await s.markRead('a', noon), isFalse);
    expect(s.mark('a')!.post, 'p2');
    expect(changes, 1);
    // a new store (app restart) reads the same mark
    expect(make().mark('a')!.at.toUtc(), noon);
    expect(s.outbox().keys, ['a']);
  });

  test('outbox is sent in batches of at most 50, newest mark per channel', () async {
    final s = make(signedIn: false);
    for (var i = 0; i < 120; i++) {
      await s.markRead('ch-$i', noon.add(Duration(seconds: i)));
    }
    await s.markRead('ch-0', noon.add(const Duration(hours: 2)));
    expect(s.outbox().length, 120);
    final s2 = make();
    await s2.flush(force: true);
    expect(api.calls, [50, 50, 20]);
    expect(s2.outbox(), isEmpty);
    expect(api.server['ch-0']!['read_at'],
        noon.add(const Duration(hours: 2)).toIso8601String());
  });

  test('debounced: several marks -> one call', () async {
    final s = make(debounce: const Duration(milliseconds: 10));
    await s.markRead('a', noon);
    await s.markRead('b', noon);
    await s.markRead('a', noon.add(const Duration(minutes: 1)));
    expect(api.calls, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(api.calls, [2]);
  });

  test('SQL 131 not deployed: kept on the phone, no retry for 30 min', () async {
    api.fail = _missing;
    final s = make();
    await s.markRead('a', noon, post: 'p1');
    await s.flush(force: true);
    await s.pull();
    expect(s.mark('a')!.at.toUtc(), noon); // local mark kept
    expect(s.outbox().keys, ['a']);
    final gets = api.gets;
    api.fail = null;
    await s.flush(force: true);
    await s.pull();
    expect(api.calls, isEmpty, reason: 'waits 30 minutes');
    expect(api.gets, gets);
    now = noon.add(const Duration(minutes: 31));
    await s.flush(force: true);
    expect(api.calls, [1]);
    expect(s.outbox(), isEmpty);
  });

  test('network errors back off (5 s, 30 s...), force skips the wait', () async {
    api.fail = const SocketException('offline');
    final s = make();
    await s.markRead('a', noon);
    await s.flush();
    expect(s.outbox().keys, ['a']);
    api.fail = null;
    await s.flush(); // within the 5 s back-off: nothing sent
    expect(api.calls, isEmpty);
    now = noon.add(const Duration(seconds: 6));
    await s.flush();
    expect(api.calls, [1]);
    // force (network back, sign-in) does not wait
    api.fail = const SocketException('offline');
    await s.markRead('b', noon.add(const Duration(hours: 1)));
    await s.flush();
    api.fail = null;
    await s.flush(force: true);
    expect(api.calls, [1, 1]);
  });

  test('pull merges forward only: the later mark wins both ways', () async {
    final s = make();
    await s.markRead('a', noon); // phone ahead
    await s.flush(force: true);
    api.server['a'] = {'channel': 'a', 'read_at': noon.subtract(const Duration(days: 1)).toIso8601String()};
    api.server['b'] = {'channel': 'b', 'read_at': noon.toIso8601String(), 'post': 'pb'};
    await s.markRead('b', noon.subtract(const Duration(hours: 3)));
    await s.flush(force: true); // server keeps its later b
    await s.pull();
    await s.flush(force: true);
    expect(s.mark('a')!.at.toUtc(), noon); // phone's later mark kept
    expect(s.mark('b')!.at.toUtc(), noon); // server's later mark taken
    expect(s.mark('b')!.post, 'pb');
    // the phone's later 'a' went back to the server
    expect(DateTime.parse(api.server['a']!['read_at'] as String).toUtc(), noon);
  });

  test('old Home rule key is migrated once', () async {
    await prefs.setString(LocalChannelUnreadSource.readKey, jsonEncode({'a': noon.toIso8601String()}));
    final s = make();
    expect(s.mark('a')!.at.toUtc(), noon);
    expect(prefs.getString(LocalChannelUnreadSource.readKey), isNull);
  });

  test('unread counts: after the mark, 48 h for a channel never opened, '
      'never future posts, preview of the newest', () async {
    String at(int h) => noon.add(Duration(hours: h)).toIso8601String();
    await prefs.setString(LocalChannelUnreadSource.feedKey('a'), jsonEncode({
      'posts': [
        {'id': 'a1', 'type': 'note', 'at': at(-100), 'text': 'old'},
        {'id': 'a2', 'type': 'note', 'at': at(-30), 'text': 'mid'},
        {'id': 'a3', 'type': 'note', 'at': at(-2), 'text': 'new\nline 2'},
        {'id': 'a4', 'type': 'note', 'at': at(5), 'text': 'tomorrow'},
      ],
    }));
    final s = make(signedIn: false);
    var u = s.unread(['a', 'zz'], 'ar');
    expect(u['a']!.count, 2); // never opened: last 48 h
    expect(u['a']!.lastPreview, 'new');
    expect(u['zz']!.count, 0);
    await s.markRead('a', noon.add(const Duration(hours: -30)), post: 'a2');
    expect(s.unread(['a'], 'ar')['a']!.count, 1);
    await s.markRead('a', noon.add(const Duration(hours: -2)), post: 'a3');
    u = s.unread(['a'], 'ar');
    expect(u['a']!.count, 0);
  });
}
