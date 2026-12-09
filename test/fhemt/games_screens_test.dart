import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/render/compact_figure.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games/level_sheets.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;

Widget _wrap(Widget child, {String lang = 'en'}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: child)),
);

List<PlayQuestion> _pool(int n) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:$i',
      kind: i < 4 ? 'boss' : const ['recall', 'concept', 'short_calc'][i % 3],
      level: i < 4 ? 3 : 1 + i % 3,
      prompt: 'Question $i?',
      options: ['right $i', 'wrong a$i', 'wrong b$i'],
      correct: 0,
      bacYear: i < 4 ? 2016 + i : null,
    ),
];

World _world(int n) =>
    buildWorld(chapterRef: 'chapter_0$n', number: n, title: 'Chapter $n', questions: _pool(40), seed: 1);

GameSession _session(LevelMode mode, {int n = 5}) {
  final items = itemsFor(_pool(n + 4).skip(4).toList(), mode, 1);
  return GameSession(
    mode: mode,
    items: items,
    timers: List.filled(items.length, mode == LevelMode.timeAttack ? 0 : 20),
    target: items.length,
    bot: planBot(level: 20, levels: List.filled(items.length, 2), timers: List.filled(items.length, 20), seed: 1),
  );
}

void main() {
  testWidgets('map: banner, 10 levels, Play on the current level, locked world line', (t) async {
    final played = <String>[];
    await t.pumpWidget(_wrap(WorldMapView(
      subject: FSubject.svt,
      worlds: [
        MapWorld(world: _world(1), unlocked: true, records: {1: const LevelRecord(stars: 2)}),
        MapWorld(world: _world(2), unlocked: false, records: const {}),
      ],
      onPlay: (w, n) => played.add('$w:$n'),
    )));
    await t.pump();
    expect(find.text('World 1'), findsOneWidget);
    expect(find.text('Real bac exercise'), findsWidgets);
    await t.tap(find.text('Play'));
    expect(played, ['0:2']);
    // world 2 is higher up the path (the map goes up)
    await t.scrollUntilVisible(find.textContaining('Read one lesson'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Read one lesson'), findsWidgets);
  });

  test('current level = first open level without a star', () {
    final w = MapWorld(world: _world(1), unlocked: true, records: {1: const LevelRecord(stars: 1), 2: const LevelRecord(stars: 3)});
    expect(currentLevel([w]), (world: 0, level: 3));
  });

  testWidgets('classic game: the bot is labelled, answers count, result at the end', (t) async {
    GameSession? done;
    final s = _session(LevelMode.classic, n: 2);
    await t.pumpWidget(_wrap(LevelGameView(
      session: s,
      accent: Colors.green,
      botName: 'Fhemt bot · level 20',
      botLevel: 20,
      botLine: 'Ready? So am I.',
      onFinished: (x) => done = x,
    )));
    expect(find.text('Fhemt bot · level 20'), findsOneWidget);
    expect(find.text('Ready? So am I.'), findsOneWidget);
    await t.tap(find.text(s.items[0].options[s.items[0].correct]));
    await t.pump();
    expect(find.text('Right!'), findsOneWidget);
    await t.tap(find.text('Next'));
    await t.pump();
    await t.tap(find.text(s.items[1].options[(s.items[1].correct + 1) % 3]));
    await t.pump();
    await t.tap(find.text('See the result'));
    await t.pump();
    expect(done?.right, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a readable figure is drawn on top of the question', (t) async {
    const svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 240 120'><text x='10' y='20' font-size='12'>u (V)</text></svg>";
    final q = PlayQuestion(
      id: 'fig', kind: 'concept', level: 2, prompt: 'Read the graph', options: const ['a', 'b', 'c'], correct: 0,
      hasFigure: true, figure: const {'asset': {'type': 'svg', 'svg': svg}},
    );
    expect(playable(q), isTrue);
    final items = itemsFor([q], LevelMode.classic, 1);
    await t.pumpWidget(_wrap(LevelGameView(
      session: GameSession(mode: LevelMode.classic, items: items, timers: const [0], target: 1),
      accent: Colors.green,
      onFinished: (_) {},
    )));
    expect(find.byType(CompactFigure), findsOneWidget);
    final fig = t.getTopLeft(find.byType(CompactFigure)).dy;
    expect(fig, lessThan(t.getTopLeft(find.text('Read the graph')).dy));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('speed true/false shows the proposed answer and True / False', (t) async {
    final s = _session(LevelMode.speedTf);
    await t.pumpWidget(_wrap(LevelGameView(session: s, accent: Colors.blue, onFinished: (_) {})));
    expect(find.text('True'), findsOneWidget);
    expect(find.text('False'), findsOneWidget);
    expect(find.text('Is this answer right?'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('find the mistake says the proposed answer is wrong', (t) async {
    final s = _session(LevelMode.findMistake);
    await t.pumpWidget(_wrap(LevelGameView(session: s, accent: Colors.blue, onFinished: (_) {})));
    expect(find.text('This answer is wrong. Pick the right one.'), findsOneWidget);
    expect(find.text(s.items[0].claim!), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('start sheet: suggested bot, never forced (can change)', (t) async {
    LevelChoice? c;
    await t.pumpWidget(_wrap(LevelStartSheet(
      title: 'World 1 · Level 3',
      mode: LevelMode.speedTf,
      lengths: GameLength.values,
      initialLength: GameLength.normal,
      suggestedBot: 30,
      showPersonality: true,
      showNoTimer: true,
      onPlay: (x) => c = x,
    )));
    expect(find.text('Fhemt bot · level 30'), findsOneWidget);
    expect(find.textContaining('Suggested for you'), findsOneWidget);
    await t.tap(find.byTooltip('Stronger bot'));
    await t.pump();
    expect(find.text('Fhemt bot · level 35'), findsOneWidget);
    await t.tap(find.text('Quick · 5'));
    await t.ensureVisible(find.text('Play'));
    await t.tap(find.text('Play'));
    expect((c?.botLevel, c?.length), (35, GameLength.quick));
  });

  testWidgets('result: a loss never mocks; 3rd star note; reactions', (t) async {
    int? sent;
    await t.pumpWidget(_wrap(LevelResultView(
      stars: 2,
      gained: 2,
      right: 9,
      total: 10,
      points: 900,
      botName: 'Fhemt bot · level 70',
      botScore: 10,
      won: false,
      thirdStarWaits: true,
      botLine: 'Close one. Every try makes you stronger.',
      reactions: true,
      onReaction: (i) => sent = i,
      onMap: () {},
    )));
    await t.pump();
    expect(find.text('The bot won this time'), findsOneWidget);
    expect(find.text('The 3rd star can be won on another day.'), findsOneWidget);
    // reactions sit behind one small link (1 main + 1 secondary max)
    expect(find.text('🤝 Good game'), findsNothing);
    await t.tap(find.byKey(const ValueKey('result-react')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('🤝 Good game'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(sent, 1);
    expect(find.text('Thanks! 🤖'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('episode top card and Continue card', (t) async {
    var opened = 0, played = 0, cont = 0;
    await t.pumpWidget(_wrap(Column(children: [
      EpisodeTopCard(accent: Colors.green, cardCount: 7, onOpenCards: () => opened++, onPlay: () => played++),
      ContinuePlayingCard(subject: FSubject.physics, worldNumber: 2, worldTitle: 'RC', level: 4, onTap: () => cont++),
    ])));
    await t.tap(find.text('Open the cards for this episode'));
    await t.tap(find.text('Play this episode'));
    expect(find.text('Continue · Level 4'), findsOneWidget);
    await t.tap(find.text('RC'));
    expect((opened, played, cont), (1, 1, 1));
    expect(find.text('RC'), findsOneWidget);
  });

  testWidgets('episode cards flip', (t) async {
    await t.pumpWidget(_wrap(EpisodeCardsView(
      cards: const [(front: 'Where?', back: 'Here\nbecause'), (front: 'Two', back: 'B')],
      accent: Colors.green,
      onDone: () {},
    )));
    expect(find.text('Where?'), findsOneWidget);
    await t.tap(find.text('Where?'));
    await t.pumpAndSettle();
    expect(find.textContaining('Here'), findsOneWidget);
  });

  test('legend label at level 100', () {
    expect(GameBot.tier(100), BotTier.legend);
  });
}
