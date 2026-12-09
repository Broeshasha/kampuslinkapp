import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

/// Founder test of build 15: the bot must answer by itself, before the
/// timer ends, visibly, and talk (friendly) when the switch is on.
Widget _wrap(Widget child) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: const Locale('en'),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: child)),
);

List<PlayQuestion> _pool(int n) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:$i',
      kind: 'recall',
      level: 2,
      prompt: 'Question $i?',
      options: ['right $i', 'wrong a$i', 'wrong b$i'],
      correct: 0,
    ),
];

GameSession _session({List<bool> right = const [true, false, true]}) {
  final items = itemsFor(_pool(right.length), LevelMode.classic, 1);
  return GameSession(
    mode: LevelMode.classic,
    items: items,
    timers: List.filled(items.length, 20),
    target: items.length,
    bot: planBot(level: 20, levels: List.filled(items.length, 2), timers: List.filled(items.length, 20), seed: 1),
  );
}

const _g = GamesStrings('en');

void main() {
  testWidgets('level game: the bot answers by itself before the timer ends, visibly', (t) async {
    final s = _session();
    await t.pumpWidget(_wrap(LevelGameView(
      session: s,
      accent: Colors.green,
      botName: 'Fhemt bot · level 20',
      botLevel: 20,
      onFinished: (_) {},
    )));
    expect(find.text(_g.botThinking), findsOneWidget);
    expect(s.botHasAnswered(0), isFalse);
    final delay = s.bot!.seconds[0];
    expect(delay, lessThan(20 * 0.81));
    await t.pump(Duration(milliseconds: (delay * 1000).round() + 50));
    expect(s.botHasAnswered(0), isTrue);
    expect(find.text(_g.botAnswered), findsOneWidget);
    // the timer has NOT run out: the student can still answer
    expect(find.text(_g.timeUp), findsNothing);
    expect(s.index, 0);
    // after the answer, the bot's pick is shown on an option
    await t.tap(find.text(s.items[0].options[s.items[0].correct]));
    await t.pump();
    expect(find.byTooltip(_g.botsPick), findsOneWidget);
  });

  testWidgets('level game: student first -> the bot answers at once, no waiting for the timer', (t) async {
    final s = _session();
    await t.pumpWidget(_wrap(LevelGameView(
      session: s,
      accent: Colors.green,
      botName: 'Fhemt bot · level 20',
      onFinished: (_) {},
    )));
    await t.tap(find.text(s.items[0].options[s.items[0].correct]));
    await t.pump();
    expect(s.botHasAnswered(0), isTrue);
    expect(find.byTooltip(_g.botsPick), findsOneWidget);
    await t.tap(find.text(_g.next));
    await t.pump();
    expect(s.index, 1);
  });

  testWidgets('personality ON: hello, then a friendly line + emoji after the answer', (t) async {
    final s = _session();
    await t.pumpWidget(_wrap(LevelGameView(
      session: s,
      accent: Colors.green,
      botName: 'Fhemt bot · level 20',
      botLine: 'Ready? So am I.',
      botTalks: true,
      onFinished: (_) {},
    )));
    expect(find.text('Ready? So am I.'), findsOneWidget);
    // a wrong answer: the bot never mocks, it encourages
    final wrong = (s.items[0].correct + 1) % s.items[0].options.length;
    await t.tap(find.text(s.items[0].options[wrong]));
    await t.pump();
    final m = botMomentFor(studentRight: false, botRight: s.bot!.right[0], streak: 0, index: 0)!;
    expect(find.text(_g.botInGame(m, respectful: false)), findsOneWidget);
    expect(find.text(GamesStrings.botEmoji(m)), findsOneWidget);
  });

  testWidgets('personality OFF / quiet bot: no lines, no emoji, the bot still answers', (t) async {
    final s = _session();
    await t.pumpWidget(_wrap(LevelGameView(
      session: s,
      accent: Colors.green,
      botName: 'Fhemt bot · level 20',
      onFinished: (_) {},
    )));
    final wrong = (s.items[0].correct + 1) % s.items[0].options.length;
    await t.tap(find.text(s.items[0].options[wrong]));
    await t.pump();
    for (final m in BotMoment.values) {
      expect(find.text(_g.botInGame(m, respectful: false)), findsNothing);
    }
    expect(s.botHasAnswered(0), isTrue);
  });

  testWidgets('first match: the bot answers before the 30 s end, with lines when on', (t) async {
    final qs = [
      for (var i = 0; i < 3; i++)
        GameQuestion(question: 'Q$i', options: ['a$i', 'b$i', 'c$i'], correct: 0),
    ];
    await t.pumpWidget(_wrap(QuizGameView(
      mode: GameMode.firstMatch,
      questions: qs,
      botAnswers: const [false, true, true],
      botSeconds: const [9, 12, 15],
      botTalks: true,
      botHello: 'I am just starting too.',
      autoAdvance: false,
    )));
    expect(find.text('I am just starting too.'), findsOneWidget);
    expect(find.text(_g.botThinking), findsOneWidget);
    await t.pump(const Duration(seconds: 9, milliseconds: 100));
    expect(find.text(_g.botAnswered), findsOneWidget);
    // default delays (no list given) stay inside 45-75% of the time
    for (final d in botDelaysFor(10, 30, 5)) {
      expect(d, inInclusiveRange(13.5, 22.5));
    }
    await t.tap(find.text('a0'));
    await t.pump();
    // the bot missed this one, the student got it: a friendly line
    expect(find.text(_g.botInGame(BotMoment.botMissed, respectful: false)), findsOneWidget);
    expect(find.byTooltip(_g.botsPick), findsOneWidget);
  });
}
