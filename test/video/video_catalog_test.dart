import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/brain/brain_config.dart' show brainEnabledProvider;
import 'package:kampuslink/data/profile/study_level.dart' show visibleModuleIdsProvider;
import 'package:kampuslink/data/video/video_models.dart';
import 'package:kampuslink/data/video/video_providers.dart';
import 'package:kampuslink/features/video/video_pages.dart' show pickPractice;
import 'package:shared_preferences/shared_preferences.dart';

String catalog(List<Map<String, Object?>> videos) => jsonEncode({'v': 1, 'videos': videos});

const okVideo = {
  'id': 'chem-c1',
  'kind': 'chapter',
  'chapter': 1,
  'skill': 'chem.c1.s1',
  'style': 'board',
  'title': {'ar': 'الأكسدة', 'fr': 'Oxydation'},
  'dur': 42,
  'bac': 0.7,
  'hd': 'v2/video/f/chem-c1/720.mp4',
  'sd': 'v2/video/f/chem-c1/480.mp4',
  'cc': {'ar': 'v2/video/f/chem-c1/ar.vtt'},
};

void main() {
  group('catalog file', () {
    test('reads a good video', () {
      final c = VideoCatalog.parse(3013, catalog([okVideo]));
      expect(c.videos, hasLength(1));
      final v = c.videos.single;
      expect((v.moduleId, v.kind, v.chapter, v.skill, v.durationS), (3013, VideoKind.chapter, 1, 'chem.c1.s1', 42));
      expect(v.path(lite: true), 'v2/video/f/chem-c1/480.mp4');
      expect(v.path(lite: false), 'v2/video/f/chem-c1/720.mp4');
      expect(v.captionPath('fr'), 'v2/video/f/chem-c1/ar.vtt'); // falls back to Arabic
      expect(v.titleIn('en'), 'الأكسدة');
    });

    test('skips bad rows: other hosts, "..", unknown kind, mistake without mc, repeats', () {
      final c = VideoCatalog.parse(3013, catalog([
        {...okVideo, 'id': 'x1', 'hd': 'https://evil.example/a.mp4'},
        {...okVideo, 'id': 'x2', 'hd': 'v2/../secret.mp4'},
        {...okVideo, 'id': 'x3', 'kind': 'ad'},
        {...okVideo, 'id': 'x4', 'kind': 'mistake'},
        {...okVideo, 'id': 'ok1'},
        {...okVideo, 'id': 'ok1'},
        {...okVideo, 'id': 'm1', 'kind': 'mistake', 'mc': 'mcA'},
      ]));
      expect([for (final v in c.videos) v.id], ['ok1', 'm1']);
    });

    test('factory names: "key" = skill, misconception_ids[0] = mc; qa review = hidden; Arabic captions only', () {
      final c = VideoCatalog.parse(3011, catalog([
        {...okVideo, 'id': 'KEY-3011-S-IMM-09', 'kind': 'skill', 'skill': null, 'key': 'S-IMM-09', 'cc': {'fr': 'v2/x/fr.vtt'}},
        {...okVideo, 'id': 'MKT-14', 'kind': 'mistake', 'misconception_ids': ['MC-SVT-002', 'MC-SVT-003']},
        {...okVideo, 'id': 'q1', 'qa': {'status': 'review'}},
        {...okVideo, 'id': 'q2', 'qa': {'status': 'pass'}},
        {...okVideo, 'id': 'bad id with spaces'},
      ]));
      expect([for (final v in c.videos) v.id], ['KEY-3011-S-IMM-09', 'MKT-14', 'q2']);
      expect(c.videos[0].skill, 'S-IMM-09');
      expect(c.videos[0].captionPath('fr'), isNull); // French captions are never used
      expect(c.videos[1].misconception, 'MC-SVT-002');
    });

    test('unreadable = no videos', () {
      expect(VideoCatalog.parse(1, 'not json').videos, isEmpty);
      expect(VideoCatalog.parse(1, '{"videos": 3}').videos, isEmpty);
    });

    test('library lookups', () {
      final lib = VideoLibrary({
        3013: VideoCatalog.parse(3013, catalog([okVideo, {...okVideo, 'id': 'm1', 'kind': 'mistake', 'mc': 'mcA'}])).videos,
      });
      expect(lib.chapterVideo(3013, 1)?.id, 'chem-c1');
      expect(lib.chapterVideo(3013, 2), isNull);
      expect(lib.mistakeVideo('mcA')?.id, 'm1');
      expect(lib.mistakeVideo('mcB'), isNull);
      expect(VideoLibrary.empty.isEmpty, isTrue);
    });
  });

  group('emergency brake', () {
    test('parse', () {
      expect(parseVideoSwitch('{"videos":"on"}'), isTrue);
      expect(parseVideoSwitch('{"videos":"OFF"}'), isFalse);
      expect(parseVideoSwitch('{"videos":"maybe"}'), isNull);
      expect(parseVideoSwitch('<html>'), isNull);
    });

    test('read at most every 6 hours; retry a failure after 30 min', () {
      const h = 3600 * 1000;
      expect(videoCheckDue(lastOkMs: null, lastTryMs: null, nowMs: 0), isTrue);
      expect(videoCheckDue(lastOkMs: 0, lastTryMs: null, nowMs: 5 * h), isFalse);
      expect(videoCheckDue(lastOkMs: 0, lastTryMs: null, nowMs: 6 * h), isTrue);
      expect(videoCheckDue(lastOkMs: 0, lastTryMs: 6 * h, nowMs: 6 * h + 60000), isFalse);
      expect(videoCheckDue(lastOkMs: 0, lastTryMs: 6 * h, nowMs: 7 * h), isTrue);
    });
  });

  group('providers', () {
    Future<ProviderContainer> make(Map<String, ({int status, String body})> files, {Map<String, Object> prefs = const {}}) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(sp),
        videoFetchProvider.overrideWithValue((path) async => files[path] ?? (status: 404, body: '')),
        visibleModuleIdsProvider.overrideWithValue(const {3013, 3014}),
        brainEnabledProvider.overrideWithValue(false),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('never read = on; catalog read; module without catalog = nothing', () async {
      final c = await make({
        videoSwitchPath: (status: 500, body: ''),
        videoCatalogPath(3013): (status: 200, body: catalog([okVideo])),
      });
      expect(c.read(videoSwitchProvider), isTrue);
      await c.read(videoLibraryProvider.future);
      await settle();
      final lib = c.read(videoLibraryNowProvider);
      expect(lib.byModule.keys, [3013]);
      expect(lib.all.single.id, 'chem-c1');
    });

    test('"off" hides every video (library empty)', () async {
      final c = await make({
        videoSwitchPath: (status: 200, body: '{"videos":"off"}'),
        videoCatalogPath(3013): (status: 200, body: catalog([okVideo])),
      });
      c.read(videoSwitchProvider);
      await settle();
      expect(c.read(videoSwitchProvider), isFalse);
      expect(c.read(videoLibraryNowProvider).isEmpty, isTrue);
    });

    test('a failed read keeps the last value (off stays off)', () async {
      final c = await make(
        {videoSwitchPath: (status: 503, body: '')},
        prefs: {'video_switch': 'off'},
      );
      expect(c.read(videoSwitchProvider), isFalse);
      await settle();
      expect(c.read(videoSwitchProvider), isFalse);
    });

    test('no catalog anywhere = no video UI', () async {
      final c = await make({videoSwitchPath: (status: 200, body: '{"videos":"on"}')});
      await c.read(videoLibraryProvider.future);
      await settle();
      expect(c.read(videoLibraryNowProvider).isEmpty, isTrue);
    });

    test('history: start, skip, practice counts', () async {
      final c = await make({});
      final v = VideoCatalog.parse(3013, catalog([okVideo])).videos.single;
      final h = c.read(videoHistoryProvider.notifier);
      await h.started(v, VideoSource.reels);
      await h.skipped(v, 900, VideoSource.reels);
      await h.practiced(v, 3, 5);
      final st = c.read(videoHistoryProvider);
      expect(st.of('chem-c1').starts, 1);
      expect(st.of('chem-c1').quickSkips, 1);
      expect(st.counts.practiceRight, 3);
      expect(st.counts.practiceAnswers, 5);
    });
  });

  test('practice pick: closest to p 0.7, at most 5', () {
    final items = [for (var i = 0; i < 8; i++) (id: i, p: i / 10)];
    expect(pickPractice(items), [7, 6, 5, 4, 3]);
    expect(pickPractice(items.take(2).toList()), [1, 0]);
  });
}
