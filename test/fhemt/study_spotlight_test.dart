import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/gallery/study_mock.dart';
import 'package:kampuslink/ui/fhemt/home/spotlight.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/study/study_models.dart';
import 'package:kampuslink/ui/fhemt/study/study_views.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

final _now = DateTime(2026, 12, 15, 20, 10);

List<SpotSlide> _slides() => [
  for (final j in mockSpotlight(_now)) ?SpotSlide.fromJson(j),
];

Widget _wrap(Widget child, {bool reduceMotion = false}) => MaterialApp(
  theme: FhemtTheme.dark(),
  locale: const Locale('en'),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(
    forceReduceMotion: reduceMotion,
    child: Scaffold(body: child),
  ),
);

void main() {
  group('spotlight rules', () {
    test('unknown slide types are skipped', () {
      expect(_slides().map((s) => s.id), isNot(contains('sp-x')));
    });

    test('a real game within 60 min goes first; max 5; max 1 personal', () {
      final out = orderSpotlight(_slides(), _now);
      expect(out.first.type, SpotType.live);
      expect(out.length, 5);
      expect(out.where((s) => s.type == SpotType.personal).length, 1);
      expect(out.map((s) => s.type), isNot(contains(SpotType.firstMatch)));
    });

    test('a game more than 60 min away does not jump to the top', () {
      final later = _now.subtract(const Duration(minutes: 90));
      final out = orderSpotlight(_slides(), later);
      expect(out.first.type, isNot(SpotType.live));
    });

    test('a slide acted on disappears', () {
      final out = orderSpotlight(_slides(), _now, actedOn: {'sp-live'});
      expect(out.map((s) => s.id), isNot(contains('sp-live')));
    });

    test('new students see first match + join channels only', () {
      final out = orderSpotlight(_slides(), _now, newStudent: true);
      expect(out.map((s) => s.type).toSet(), {
        SpotType.firstMatch,
        SpotType.joinChannels,
      });
    });

    test('ended slides are hidden', () {
      final after = _now.add(const Duration(hours: 2));
      final out = orderSpotlight(_slides(), after);
      expect(out.map((s) => s.id), isNot(contains('sp-live')));
    });
  });

  group('study rules', () {
    test('check questions every 3 blocks, never after the last block', () {
      expect(checkPlacement(10, 5), {2: 0, 5: 1, 8: 2});
      expect(checkPlacement(3, 2), {});
      expect(checkPlacement(9, 1), {2: 0});
    });

    test('sizes use Western digits', () {
      expect(sizeLabel(420), '420 KB');
      expect(sizeLabel(1240), '1.2 MB');
    });

    test('mastered from 80%', () {
      const u = StudyUnit(
        index: 1,
        title: 'x',
        lessonsTotal: 4,
        quizScore: 0.8,
      );
      expect(u.mastered, isTrue);
      const v = StudyUnit(
        index: 1,
        title: 'x',
        lessonsTotal: 4,
        quizScore: 0.79,
      );
      expect(v.mastered, isFalse);
    });
  });

  group('widgets', () {
    testWidgets('carousel: small counts are hidden (no fake crowds)', (
      tester,
    ) async {
      final slide = SpotSlide.fromJson({
        'id': 'r',
        'type': 'room',
        'params': {'title': 'Room', 'count': 3},
      })!;
      await tester.pumpWidget(
        _wrap(
          SpotlightCarousel(slides: [slide], now: _now),
          reduceMotion: true,
        ),
      );
      expect(find.textContaining('studying now'), findsNothing);
    });

    testWidgets('carousel: no auto-advance with reduce motion', (tester) async {
      final slides = orderSpotlight(_slides(), _now);
      await tester.pumpWidget(
        _wrap(SpotlightCarousel(slides: slides, now: _now), reduceMotion: true),
      );
      final page = tester.widget<PageView>(find.byType(PageView));
      await tester.pump(const Duration(seconds: 6));
      expect(page.controller!.page, 0);
    });

    testWidgets('carousel: offline live slide needs internet', (tester) async {
      final slides = orderSpotlight(_slides(), _now);
      await tester.pumpWidget(
        _wrap(
          SpotlightCarousel(slides: slides, now: _now, offline: true),
          reduceMotion: true,
        ),
      );
      expect(find.text('Needs internet'), findsOneWidget);
    });

    testWidgets('check question: skip hides it, answer shows feedback', (
      tester,
    ) async {
      final q = mockChecks('en')[1];
      await tester.pumpWidget(
        _wrap(CheckQuestionCard(question: q, accent: Colors.blue)),
      );
      await tester.tap(find.text('+II'));
      await tester.pump();
      expect(find.textContaining('The right answer:'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
    });

    testWidgets('paper question shows the self-check list', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const ExamQuestionView(
            accent: Colors.blue,
            exercise: 1,
            points: 3,
            index: 4,
            total: 6,
            timeLeft: '12:05',
            question: 'Sketch it',
            selfCheck: ['axes', 'curve'],
          ),
        ),
      );
      expect(find.text('Answer on paper'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
    });
  });
}
