import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/home/game_spots.dart';
import 'package:kampuslink/ui/fhemt/home/spot_image_cache.dart';
import 'package:kampuslink/ui/fhemt/home/spotlight.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

// Tuesday 15 Dec 2026, 19:40 (Night Battle at 20:30)
final _now = DateTime(2026, 12, 15, 19, 40);

NbSpot _nb(DateTime startsAt) => NbSpot(
  gameId: 'nb-x-se',
  subject: FSubject.physics,
  subjectLabel: 'Physics',
  startsAt: startsAt,
);

Widget _wrap(Widget child, String lang) => MaterialApp(
  theme: FhemtTheme.dark(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(
    forceReduceMotion: true,
    child: Scaffold(body: child),
  ),
);

void main() {
  group('game slides', () {
    test('nothing unlocked -> no slide', () {
      expect(gameSpotSlides(now: _now), isEmpty);
    });

    test('each unlocked game makes one slide, with a picture and no count', () {
      final out = gameSpotSlides(
        now: _now,
        botLevel: 34,
        botModuleId: 3002,
        newWorld: const NewWorldSpot(
          moduleId: 3002,
          chapterRef: 'c2',
          number: 2,
          title: 'Waves',
          subject: FSubject.physics,
        ),
        nightBattle: _nb(DateTime(2026, 12, 15, 20, 30)),
        challengeFriend: true,
      );
      expect(out.map((s) => s.type), [
        SpotType.nightBattle,
        SpotType.newWorld,
        SpotType.playBot,
        SpotType.challengeFriend,
      ]);
      for (final s in out) {
        expect(s.image, startsWith('v1/home/img/game_'));
        expect(s.params.containsKey('count'), isFalse);
      }
    });

    test('Thursday game is Bac Night', () {
      final out = gameSpotSlides(
        now: DateTime(2026, 12, 17, 18),
        nightBattle: _nb(DateTime(2026, 12, 17, 20, 30)),
      );
      expect(out.single.type, SpotType.bacNight);
    });

    test('a finished game is not shown', () {
      final out = gameSpotSlides(
        now: DateTime(2026, 12, 15, 21, 30),
        nightBattle: _nb(DateTime(2026, 12, 15, 20, 30)),
      );
      expect(out, isEmpty);
    });

    test('play the bot comes back the next day once acted on', () {
      final a = gameSpotSlides(now: _now, botLevel: 5, botModuleId: 3002);
      final b = gameSpotSlides(
        now: _now.add(const Duration(days: 1)),
        botLevel: 5,
        botModuleId: 3002,
      );
      expect(a.single.id, isNot(b.single.id));
    });
  });

  group('ordering with server slides', () {
    final server = SpotSlide(
      id: 'srv',
      type: SpotType.newContent,
      params: const {'title': 'New'},
      priority: 100,
    );

    test('Night Battle goes first from 60 min before', () {
      final slides = [
        server,
        ...gameSpotSlides(
          now: _now,
          nightBattle: _nb(DateTime(2026, 12, 15, 20, 30)),
        ),
      ];
      expect(orderSpotlight(slides, _now).first.type, SpotType.nightBattle);
    });

    test('earlier in the day it is shown, by priority', () {
      final noon = DateTime(2026, 12, 15, 12);
      final slides = [
        server,
        ...gameSpotSlides(
          now: noon,
          nightBattle: _nb(DateTime(2026, 12, 15, 20, 30)),
        ),
      ];
      expect(orderSpotlight(slides, noon).map((s) => s.id), [
        'srv',
        'g_nb_nb-x-se',
      ]);
    });

    test('acted on -> gone; max 5', () {
      final slides = gameSpotSlides(
        now: _now,
        botLevel: 5,
        botModuleId: 3002,
        challengeFriend: true,
      );
      final out = orderSpotlight(slides, _now, actedOn: {slides.first.id});
      expect(out.length, 1);
      final many = [
        for (var i = 0; i < 8; i++)
          SpotSlide(id: '$i', type: SpotType.newContent, params: const {}),
        ...slides,
      ];
      expect(orderSpotlight(many, _now).length, 5);
    });
  });

  test('image cache file names are safe', () {
    expect(
      SpotImageCache.fileName('https://files.kampus-link.com/v1/home/img/game_robot.webp'),
      '_v1_home_img_game_robot.webp',
    );
  });

  for (final lang in ['ar', 'fr']) {
    testWidgets('game slides draw in $lang on a 360 phone', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final slides = orderSpotlight(
        gameSpotSlides(
          now: _now,
          botLevel: 34,
          botModuleId: 3002,
          newWorld: const NewWorldSpot(
            moduleId: 3002,
            chapterRef: 'c2',
            number: 2,
            title: 'Waves and a very long chapter title that must not overflow',
            subject: FSubject.physics,
          ),
          nightBattle: _nb(DateTime(2026, 12, 15, 20, 30)),
          challengeFriend: true,
        ),
        _now,
      );
      await tester.pumpWidget(
        _wrap(SpotlightCarousel(slides: slides, now: _now), lang),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // countdown under the hour
      expect(find.textContaining('50:00'), findsOneWidget);
    });
  }
}
