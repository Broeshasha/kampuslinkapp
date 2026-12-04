import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/gallery/core_mock.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;

Widget _wrap(Widget child, {bool reduceMotion = true}) => MaterialApp(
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
  test('the bot is decided before the game (same seed = same answers)', () {
    final a = botAnswersFor(5, 0.55, 7);
    expect(botAnswersFor(5, 0.55, 7), a);
    expect(a.length, 5);
  });

  testWidgets('first match shows the labelled bot', (tester) async {
    await tester.pumpWidget(
      _wrap(
        QuizGameView(
          mode: GameMode.firstMatch,
          questions: mockFirstMatch('en'),
          botAnswers: botAnswersFor(5, 0.55, 7),
          autoAdvance: false,
        ),
      ),
    );
    expect(find.text('Fhemt bot'), findsOneWidget);
    expect(find.text('beginner'), findsOneWidget);
  });

  testWidgets('Daily 5 wrong answer -> solution + review this lesson', (
    tester,
  ) async {
    final qs = mockDaily5('en');
    await tester.pumpWidget(
      _wrap(
        QuizGameView(mode: GameMode.daily5, questions: qs, autoAdvance: false),
      ),
    );
    await tester.tap(find.text(qs[0].options[0]));
    await tester.pump();
    expect(find.text('Solution'), findsOneWidget);
    expect(find.textContaining('Review this lesson'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
  });

  testWidgets('Daily 5 right answer -> solution + streak tick', (tester) async {
    final qs = mockDaily5('en');
    await tester.pumpWidget(
      _wrap(
        QuizGameView(mode: GameMode.daily5, questions: qs, autoAdvance: false),
      ),
    );
    await tester.tap(find.text(qs[0].options[qs[0].correct]));
    await tester.pump();
    expect(find.text('+1 day for your streak'), findsOneWidget);
    expect(find.textContaining('Review this lesson'), findsNothing);
  });

  testWidgets('combo after 3 right answers', (tester) async {
    await tester.pumpWidget(
      _wrap(
        QuizGameView(
          mode: GameMode.daily5,
          questions: mockDaily5('en'),
          startIndex: 2,
          initialAnswers: const [1, 0, 0],
          showFeedbackNow: true,
          autoAdvance: false,
        ),
      ),
    );
    expect(find.text('3 in a row ⚡'), findsOneWidget);
  });

  testWidgets('time up counts as a wrong answer', (tester) async {
    await tester.pumpWidget(
      _wrap(
        QuizGameView(
          mode: GameMode.daily5,
          questions: mockDaily5('en'),
          secondsPerQuestion: 3,
          autoAdvance: false,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text("Time's up"), findsOneWidget);
  });

  testWidgets('done screen: flame +1 at once with reduce motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const Daily5DoneView(score: 4, streakBefore: 5)),
    );
    await tester.pump();
    expect(find.text('6'), findsOneWidget);
    expect(find.text('+50 XP'), findsOneWidget);
  });

  testWidgets(
    'reminder: button off until a time is chosen; never after 22:00',
    (tester) async {
      String? chosen = 'unset';
      await tester.pumpWidget(
        _wrap(ReminderPromptView(onChoose: (v) => chosen = v)),
      );
      final remind = find.widgetWithText(FilledButton, 'Remind me');
      expect(tester.widget<FilledButton>(remind).onPressed, isNull);
      for (final t in ['18:30', '20:30', '21:30']) {
        expect(find.text(t), findsOneWidget);
      }
      await tester.tap(find.text('After dinner'));
      await tester.pump();
      await tester.tap(remind);
      expect(chosen, 'after_dinner');
      await tester.tap(find.text('Not now'));
      expect(chosen, isNull);
    },
  );

  test('daily5 file -> questions; broken ones dropped; year only if real', () {
    final doc = {
      'schema': 1,
      'questions': [
        {
          'id': 'q:1',
          'subject': 'phys',
          'correct': 1,
          'bac_year': 2023,
          'ar': {
            'prompt': 'س',
            'options': ['أ', 'ب'],
            'solution': 'ح',
          },
          'en': {
            'prompt': 'Q',
            'options': ['a', 'b'],
            'solution': 'S',
          },
          'lesson_title': {'ar': 'درس', 'en': 'Lesson'},
        },
        {
          'id': 'q:2',
          'subject': 'svt',
          'correct': 7,
          'ar': {
            'prompt': 'س',
            'options': ['أ', 'ب'],
            'solution': 'ح',
          },
        },
        {
          'id': 'q:3',
          'subject': 'math',
          'correct': 0,
          'ar': {
            'prompt': 'س',
            'options': ['أ', 'ب'],
            'solution': 'ح',
          },
        },
      ],
    };
    final en = daily5FromJson(doc, 'en');
    expect(en.length, 2);
    expect(en.first.question, 'Q');
    expect(en.first.year, 2023);
    expect(en.first.lessonTitle, 'Lesson');
    expect(en.last.year, isNull);
    // French: bac content stays Arabic
    expect(daily5FromJson(doc, 'fr').first.question, 'س');
  });

  test('TM Daily 5: a French-subject question (fr + en only) shows in French to an Arabic-language student', () {
    final doc = {
      'questions': [
        {
          'subject': 'french',
          'correct': 0,
          'fr': {
            'prompt': 'La thèse est…',
            'options': ['une idée défendue', 'un exemple'],
            'solution': 'S',
          },
          'en': {
            'prompt': 'The thesis is…',
            'options': ['an idea defended', 'an example'],
            'solution': 'S',
          },
        },
        {
          'subject': 'arabic',
          'correct': 1,
          'ar': {
            'prompt': 'ما إعراب…',
            'options': ['أ', 'ب'],
            'solution': 'ح',
          },
        },
      ],
    };
    final ar = daily5FromJson(doc, 'ar');
    expect(ar.length, 2);
    expect(ar.first.question, 'La thèse est…');
    expect(ar.first.subject, FSubject.french);
    expect(ar.last.subject, FSubject.arabic);
  });
}
