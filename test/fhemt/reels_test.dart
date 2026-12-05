import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/gallery/reels_mock.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/reels/reels_models.dart';
import 'package:kampuslink/ui/fhemt/reels/reels_view.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: FhemtTheme.dark(),
  locale: const Locale('en'),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: child)),
);

void main() {
  group('feed rules', () {
    test('zero videos: the base feed, never empty', () {
      final feed = buildReelFeed(base: mockReelBase());
      expect(feed.length, mockReelBase().length);
      expect(feed.where((i) => i.kind == ReelKind.video), isEmpty);
    });

    test('nothing at all -> fallback items, never an empty state', () {
      final fb = mockReelBase().take(1).toList();
      expect(buildReelFeed(base: const [], fallback: fb), fb);
    });

    test('videos mixed in; an important video is followed by its quiz', () {
      final feed = buildReelFeed(
        base: mockReelBase(),
        videos: mockReelVideos(),
      );
      final v1 = feed.indexWhere((i) => i.id == 'v1');
      expect(feed[v1 + 1].data['after_video'], isTrue);
      expect(feed.where((i) => i.kind == ReelKind.video).length, 2);
      // every base item is still there
      for (final b in mockReelBase()) {
        expect(feed.any((i) => i.id == b.id), isTrue, reason: b.id);
      }
    });

    test('at most 3 videos in a row, then other items', () {
      final many = [
        for (var i = 0; i < 9; i++)
          ReelItem(
            id: 'v$i',
            kind: ReelKind.video,
            subject: mockReelBase().first.subject,
            data: const {},
          ),
      ];
      final feed = buildReelFeed(base: mockReelBase(), videos: many);
      var run = 0, maxRun = 0;
      for (final i in feed) {
        run = i.kind == ReelKind.video ? run + 1 : 0;
        if (run > maxRun) maxRun = run;
      }
      expect(maxRun, lessThanOrEqualTo(3));
    });

    test('offline: only items saved on the phone', () {
      final feed = buildReelFeed(
        base: mockReelBase(),
        videos: mockReelVideos(),
        offline: true,
      );
      expect(feed.every((i) => i.cached), isTrue);
      expect(feed.any((i) => i.id == 'v2'), isFalse);
    });
  });

  group('player rules', () {
    test('Wi-Fi autoplays; mobile data shows the cover until one tap', () {
      expect(
        decidePlay(
          net: Net.wifi,
          cached: false,
          sessionUnlocked: false,
          silent: false,
        ).autoplay,
        isTrue,
      );
      final m = decidePlay(
        net: Net.mobile,
        cached: false,
        sessionUnlocked: false,
        silent: false,
      );
      expect(m.autoplay, isFalse);
      expect(m.showCover, isTrue);
      expect(
        decidePlay(
          net: Net.mobile,
          cached: false,
          sessionUnlocked: true,
          silent: false,
        ).autoplay,
        isTrue,
      );
    });

    test('cached always autoplays; never = never; silent = full captions', () {
      expect(
        decidePlay(
          net: Net.mobile,
          cached: true,
          sessionUnlocked: false,
          silent: false,
        ).autoplay,
        isTrue,
      );
      expect(
        decidePlay(
          net: Net.wifi,
          cached: true,
          sessionUnlocked: true,
          silent: false,
          autoplaySetting: 'never',
        ).autoplay,
        isFalse,
      );
      expect(
        decidePlay(
          net: Net.wifi,
          cached: false,
          sessionUnlocked: false,
          silent: true,
        ).fullCaptions,
        isTrue,
      );
    });

    test('a stall over 4 seconds offers read-it-instead', () {
      expect(stallLimit, const Duration(seconds: 4));
    });
  });

  group('widgets', () {
    testWidgets('mobile data: cover with play and size; one tap plays', (
      tester,
    ) async {
      final v2 = mockReelVideos()[1];
      await tester.pumpWidget(_wrap(ReelsView(items: [v2], net: Net.mobile)));
      expect(find.textContaining('1.2 MB'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      expect(find.textContaining('1.2 MB'), findsNothing);
    });

    testWidgets('stalled video shows the read-it-instead card', (tester) async {
      await tester.pumpWidget(
        _wrap(
          ReelsView(
            items: [mockReelVideos().first],
            videoLook: VideoLook.stalled,
          ),
        ),
      );
      expect(find.text('Video not working? Read it instead'), findsOneWidget);
      expect(find.text('Key moments'), findsOneWidget);
    });

    testWidgets('flash card flips on tap', (tester) async {
      final flash = mockReelBase().firstWhere((i) => i.kind == ReelKind.flash);
      await tester.pumpWidget(_wrap(ReelsView(items: [flash])));
      expect(find.textContaining('mRNA'), findsOneWidget);
      await tester.tap(find.textContaining('mRNA'));
      await tester.pump();
      expect(find.textContaining('ribosomes'), findsOneWidget);
    });
  });
}
