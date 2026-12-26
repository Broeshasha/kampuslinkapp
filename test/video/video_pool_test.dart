import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/video/video_cache.dart';
import 'package:kampuslink/data/video/video_models.dart';
import 'package:kampuslink/data/video/video_policy.dart';
import 'package:kampuslink/features/video/video_player_pool.dart';
import 'package:video_player/video_player.dart';

/// No platform player in unit tests: initialize / dispose are counted.
class FakeController extends VideoPlayerController {
  FakeController(super.url) : super.networkUrl();
  static var live = 0;
  static var made = 0;
  bool gone = false;

  @override
  Future<void> initialize() async {
    made++;
    live++;
    value = value.copyWith(isInitialized: true, duration: const Duration(seconds: 30));
  }

  @override
  Future<void> dispose() async {
    if (!gone) live--;
    gone = true;
    await super.dispose(); // never initialized = no platform call
  }
}

VideoItem v(String id) => VideoItem(id: id, moduleId: 3013, kind: VideoKind.skill, hd: 'v2/video/f/$id/720.mp4', sd: 'v2/video/f/$id/480.mp4');

void main() {
  late VideoCache cache;
  setUp(() => cache = VideoCache(budget: () => 0));
  tearDown(() => cache.close());

  test('never more than 2 live players; off-screen ones are disposed', () async {
    FakeController.live = 0;
    FakeController.made = 0;
    final urls = <Uri>[];
    final pool = VideoPlayerPool(
      cache: cache,
      fetch: (_) async => (status: 404, body: ''),
      factory: (url, _) {
        urls.add(url);
        return FakeController(url);
      },
    );
    for (var i = 0; i < 12; i++) {
      final a = pool.handleFor(v('v$i'), lite: true, lang: 'ar');
      final b = pool.handleFor(v('v${i + 1}'), lite: true, lang: 'ar');
      pool.keepOnly({a.id, b.id});
      await a.controller;
      await b.controller;
      await Future<void>.delayed(Duration.zero);
      expect(pool.liveCount, lessThanOrEqualTo(maxLivePlayers));
      expect(FakeController.live, lessThanOrEqualTo(maxLivePlayers), reason: 'step $i');
    }
    expect(urls.first.queryParameters['p'] ?? urls.first.path, endsWith('480.mp4')); // lite = 480p
    // the same video twice = the same player (no second instance)
    final made = FakeController.made;
    pool.handleFor(v('v12'), lite: true, lang: 'ar');
    expect(FakeController.made, made);
    pool.disposeAll();
    await Future<void>.delayed(Duration.zero);
    expect(FakeController.live, 0);
  });

  test('a third player pushes out the oldest one that is not kept', () async {
    FakeController.live = 0;
    final pool = VideoPlayerPool(
      cache: cache,
      fetch: (_) async => (status: 404, body: ''),
      factory: (url, _) => FakeController(url),
    );
    final a = pool.handleFor(v('a'), lite: false, lang: 'fr');
    final b = pool.handleFor(v('b'), lite: false, lang: 'fr');
    await a.controller;
    await b.controller;
    pool.keepOnly({'b'});
    final c = pool.handleFor(v('c'), lite: false, lang: 'fr');
    await c.controller;
    await Future<void>.delayed(Duration.zero);
    expect(a.disposed, isTrue);
    expect(b.disposed, isFalse);
    expect(pool.liveIds.toSet(), {'b', 'c'});
    expect(FakeController.live, 2);
  });
}
