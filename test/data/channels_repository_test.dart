import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.parse('2026-12-15T14:00:00+01:00');
  Map<String, Object?> post(String id, String at) => {'id': id, 'type': 'poll', 'at': at};
  final feed = jsonEncode({
    'posts': [
      post('old', '2026-12-01T13:00:00+01:00'), // older than 7 days
      post('yesterday', '2026-12-14T13:00:00+01:00'),
      post('now', '2026-12-15T13:00:00+01:00'),
      post('tonight', '2026-12-15T21:30:00+01:00'), // not yet
    ],
  });

  Future<(ChannelsRepository, List<String>)> make({bool online = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sent = <String>[];
    final repo = ChannelsRepository(
      prefs: prefs,
      now: () => now,
      token: () => 'tok',
      http: (method, url, headers, [body]) async {
        if (!online) throw Exception('offline');
        if (url.path.endsWith('/feed.json')) return http.Response(feed, 200);
        if (url.path == '/v1/act') {
          sent.add(body!);
          return http.Response(jsonEncode({'post': {'my_choice': 1}}), 200);
        }
        return http.Response('{}', 404);
      },
    );
    return (repo, sent);
  }

  test('feed: last 7 days up to now; kept on the phone for offline', () async {
    final (repo, _) = await make();
    final posts = await repo.feed('se-physics');
    expect(posts!.map((p) => p['id']), ['yesterday', 'now']);
    final offline = ChannelsRepository(
      prefs: repo.prefs,
      now: () => now,
      token: () => 'tok',
      http: (m, u, h, [b]) async => throw Exception('offline'),
    );
    expect((await offline.feed('se-physics'))!.map((p) => p['id']), ['yesterday', 'now']);
  });

  test('taps offline: shown at once, sent later in order', () async {
    var (repo, sent) = await make(online: false);
    expect(await repo.act('se-physics', 'now', 'poll', 1), isNull);
    expect(await repo.act('se-physics', 'now', 'react', '🔥'), isNull);
    expect(repo.localActs()['now'], {'poll': 1, 'react': '🔥'});
    final online = ChannelsRepository(
      prefs: repo.prefs,
      now: () => now,
      token: () => 'tok',
      http: (m, u, h, [b]) async {
        sent.add(b!);
        return http.Response('{"post":{}}', 200);
      },
    );
    await online.flush();
    expect(sent.map((b) => jsonDecode(b)['action']), ['poll', 'react']);
    sent.clear();
    await online.flush();
    expect(sent, isEmpty); // nothing left
  });

  test('merge: own tap counted once; poll % only when the server sends it', () {
    final m = mergePost(
      {'id': 'p', 'type': 'poll'},
      {'reactions': {'👍': 3}, 'my_reaction': '👍', 'my_choice': 2},
      {'react': '🔥'},
    );
    expect(m['reactions'], {'👍': 2, '🔥': 1});
    expect(m['my_reaction'], '🔥');
    expect(m['my_choice'], 2);
    expect(m.containsKey('counts'), isFalse);
    final m2 = mergePost({'id': 'p'}, {'poll_counts': [5, 2], 'my_choice': 0, 'hidden': true}, null);
    expect(m2['counts'], [5, 2]);
    expect(m2['hidden'], isTrue);
  });

  test('which channels: official + my stream suggested + whatever I joined', () {
    final index = [
      {'id': 'official', 'kind': 'official', 'name': 'O'},
      {'id': 'se-physics', 'kind': 'subject', 'stream': 'se', 'subject': 'physics', 'name': 'P'},
      {'id': 'm-maths', 'kind': 'subject', 'stream': 'm', 'subject': 'maths', 'name': 'M'},
      {'id': 'm-svt', 'kind': 'subject', 'stream': 'm', 'subject': 'svt', 'name': 'S'},
    ];
    final list = channelsFor(index, {'m-svt': true}, 'se', 'ar');
    expect(list.map((c) => c.id), ['official', 'se-physics', 'm-svt']);
    expect(list.last.joined, isTrue);
    expect(list.last.push, isTrue);
    expect(list[1].joined, isFalse);
  });
}
