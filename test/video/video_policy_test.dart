import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/video/video_policy.dart';

const mb = 1024 * 1024;

void main() {
  group('preload policy (founder 19 Dec)', () {
    test('Wi-Fi + > 3 GB phone: 3 ahead, 720p, head files', () {
      final p = preloadPlan(const VideoNetState(online: true, metered: false, dataSaver: false, lowRam: false));
      expect(p.ahead, 3);
      expect(p.lite, isFalse);
      expect(p.headBytes, greaterThan(0));
    });

    test('mobile data: next 1 only, lite 480p, no head files', () {
      final p = preloadPlan(const VideoNetState(online: true, metered: true, dataSaver: false, lowRam: false));
      expect((p.ahead, p.lite, p.headBytes), (1, true, 0));
    });

    test('data saver on Wi-Fi: next 1, lite', () {
      final p = preloadPlan(const VideoNetState(online: true, metered: false, dataSaver: true, lowRam: false));
      expect((p.ahead, p.lite), (1, true));
    });

    test('low-RAM phone (<= 3 GB) on Wi-Fi: next 1, lite', () {
      final p = preloadPlan(const VideoNetState(online: true, metered: false, dataSaver: false, lowRam: true));
      expect((p.ahead, p.lite), (1, true));
    });

    test('unknown phone state = the careful side', () {
      final p = preloadPlan(VideoNetState.unknown);
      expect((p.ahead, p.lite, p.headBytes), (1, true, 0));
    });

    test('offline: nothing ahead', () {
      final p = preloadPlan(const VideoNetState(online: false, metered: false, dataSaver: false, lowRam: false));
      expect(p.ahead, 0);
    });

    test('slots: never more than 2 live players; 2nd-3rd next = heads', () {
      final full = preloadPlan(const VideoNetState(online: true, metered: false, dataSaver: false, lowRam: false));
      final s = preloadSlots(4, 20, full);
      expect(s.live, [4, 5]);
      expect(s.heads, [6, 7]);
      expect(s.live.length, lessThanOrEqualTo(maxLivePlayers));
      final lite = preloadSlots(4, 20, preloadPlan(VideoNetState.unknown));
      expect(lite.live, [4, 5]);
      expect(lite.heads, isEmpty);
    });

    test('slots at the end of the feed', () {
      final full = preloadPlan(const VideoNetState(online: true, metered: false, dataSaver: false, lowRam: false));
      expect(preloadSlots(9, 10, full).live, [9]);
      expect(preloadSlots(9, 10, full).heads, isEmpty);
      expect(preloadSlots(7, 10, full).heads, [9]);
      final off = preloadPlan(const VideoNetState(online: false, metered: true, dataSaver: false, lowRam: true));
      expect(preloadSlots(0, 10, off).live, [0]);
    });
  });

  group('disk cache', () {
    test('200 MB, 100 MB when less than 1 GB free, unknown = 200 MB', () {
      expect(videoCacheBudget(null), 200 * mb);
      expect(videoCacheBudget(5 * 1024 * mb), 200 * mb);
      expect(videoCacheBudget(900 * mb), 100 * mb);
    });

    test('LRU: oldest first until it fits; the playing file is kept', () {
      final e = [
        const CacheEntry('a', 80 * mb, 100),
        const CacheEntry('b', 80 * mb, 300),
        const CacheEntry('c', 80 * mb, 200),
      ];
      expect(lruEvictions(e, 200 * mb), ['a']);
      expect(lruEvictions(e, 100 * mb), ['a', 'c']);
      expect(lruEvictions(e, 100 * mb, keep: {'a'}), ['c', 'b']);
      expect(lruEvictions(e, 300 * mb), isEmpty);
    });
  });

  group('healthy use', () {
    test('a break after every 10 videos', () {
      expect(offerBreakAfter(0), isFalse);
      expect(offerBreakAfter(9), isFalse);
      expect(offerBreakAfter(10), isTrue);
      expect(offerBreakAfter(11), isFalse);
      expect(offerBreakAfter(20), isTrue);
    });

    test('rest time 23:00-05:00', () {
      expect(isRestTime(DateTime(2026, 12, 19, 22, 59)), isFalse);
      expect(isRestTime(DateTime(2026, 12, 19, 23, 0)), isTrue);
      expect(isRestTime(DateTime(2026, 12, 20, 2, 0)), isTrue);
      expect(isRestTime(DateTime(2026, 12, 20, 5, 0)), isFalse);
    });

    test('quartiles', () {
      expect(quartilesReached(0, 40000), isEmpty);
      expect(quartilesReached(10000, 40000), [25]);
      expect(quartilesReached(30000, 40000), [25, 50, 75]);
      expect(quartilesReached(5, 0), isEmpty);
    });
  });
}
