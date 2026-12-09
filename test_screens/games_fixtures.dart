// Real reviewed items (SVT chapter 2, module 3001, from the CDN duel pool)
// for the games screens in responsive_test.dart and games_test.dart.
// Not a test file itself (no _test suffix).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/game_timers.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games/level_sheets.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

final _fixture = jsonDecode(File('test_screens/fixtures/games_svt_ch2.json').readAsStringSync()) as Map<String, dynamic>;

/// Bac content is ar + en: French UI shows the Arabic (as in the app).
String _contentLang(String lang) => lang == 'en' ? 'en' : 'ar';

List<PlayQuestion> gamesQuestions(String lang) => [
  for (final q in (_fixture['questions'] as List).cast<Map<String, dynamic>>())
    PlayQuestion(
      id: q['id'] as String,
      kind: q['kind'] as String,
      level: q['level'] as int,
      prompt: q[_contentLang(lang)]['prompt'] as String,
      options: [for (final o in q[_contentLang(lang)]['options'] as List) '$o'],
      correct: q['correct'] as int,
      solution: q[_contentLang(lang)]['solution'] as String,
      chapterRef: 'chapter_02',
      bacYear: q['bac'] as int?,
      points: q['points'] as int,
      poolTimer: q['timer'] as int,
    ),
];

String _title(String lang) => '${(_fixture['chapter'] as Map)['title'][_contentLang(lang)]}';

World gamesWorld(String lang, {int number = 2}) => buildWorld(
  chapterRef: 'chapter_0$number',
  number: number,
  title: _title(lang),
  questions: gamesQuestions(lang),
  seed: 7,
);

Widget gamesMap(String lang) => WorldMapView(
  subject: FSubject.svt,
  worlds: [
    MapWorld(
      world: gamesWorld(lang, number: 1),
      unlocked: true,
      records: {for (var n = 1; n <= 10; n++) n: LevelRecord(stars: n == 10 ? 1 : 3 - n % 2)},
    ),
    MapWorld(
      world: gamesWorld(lang),
      unlocked: true,
      records: const {1: LevelRecord(stars: 3), 2: LevelRecord(stars: 2), 3: LevelRecord(stars: 1)},
    ),
    MapWorld(world: gamesWorld(lang, number: 3), unlocked: false, records: const {}),
  ],
  onPlay: (_, _) {},
);

GameSession gamesSession(String lang, LevelMode mode, {int n = 10}) {
  final w = gamesWorld(lang);
  final level = w.levels[worldPlan.indexOf(mode)];
  final qs = drawQuestions(level, mode == LevelMode.timeAttack ? 30 : n, seen: const {}, seed: 3);
  final timers = [for (final q in qs) mode == LevelMode.timeAttack ? 0 : GameTimers.seconds(q, mode, smart: true)];
  return GameSession(
    mode: mode,
    items: itemsFor(qs, mode, 5),
    timers: timers,
    target: n,
    bot: planBot(level: 24, levels: [for (final q in qs) q.level], timers: [for (final _ in qs) 20], seed: 9),
  );
}

Widget gamesLevel(String lang, LevelMode mode, {bool answered = false}) {
  final g = GamesStrings(lang);
  final s = gamesSession(lang, mode);
  if (answered) {
    s.answer(s.items[0].correct);
  }
  return LevelGameView(
    session: s,
    accent: FhemtColors.light.chapter(FSubject.svt, 1),
    botName: g.botName(24),
    botLevel: 24,
    botLine: g.botHello(GameBot.tier(24), respectful: false),
    onFinished: (_) {},
    onLeave: () {},
  );
}

Widget gamesStart(String lang) {
  final g = GamesStrings(lang);
  return Align(
    alignment: Alignment.bottomCenter,
    child: LevelStartSheet(
      title: '${g.worldLevel(2, 7)} · ${_title(lang)}',
      mode: LevelMode.survival,
      lengths: GameLength.values,
      initialLength: GameLength.normal,
      suggestedBot: 24,
      accent: FhemtColors.light.chapter(FSubject.svt, 1),
      showPersonality: true,
      showNoTimer: true,
      onPlay: (_) {},
    ),
  );
}

Widget gamesResult(String lang, {bool won = true}) {
  final g = GamesStrings(lang);
  return LevelResultView(
    stars: won ? 2 : 1,
    gained: won ? 2 : 0,
    right: won ? 9 : 6,
    total: 10,
    points: won ? 1150 : 600,
    accent: FhemtColors.light.chapter(FSubject.svt, 1),
    botName: g.botName(24),
    botLevel: 24,
    botScore: won ? 6 : 7,
    won: won,
    thirdStarWaits: won,
    seenSome: !won,
    botLine: g.botAfter(studentWon: won, respectful: false),
    reactions: true,
    onNext: () {},
    onAgain: () {},
    onMap: () {},
  );
}

Widget gamesEpisode(String lang) => ListView(
  padding: const EdgeInsets.all(16),
  children: [
    EpisodeTopCard(accent: FSubject.svt.color, cardCount: 7, onOpenCards: () {}, onPlay: () {}),
    const SizedBox(height: 16),
    TestYourselfButton(accent: FSubject.svt.color, onTap: () {}),
    const SizedBox(height: 16),
    ContinuePlayingCard(
      subject: FSubject.svt,
      worldNumber: 2,
      worldTitle: _title(lang),
      level: 4,
      onTap: () {},
    ),
  ],
);

Widget gamesCards(String lang) => EpisodeCardsView(
  cards: [
    for (final c in (_fixture['cards'] as List).cast<Map<String, dynamic>>())
      (front: '${c[_contentLang(lang)]['front']}', back: '${c[_contentLang(lang)]['back']}'),
  ],
  accent: FSubject.svt.color,
  onDone: () {},
);

/// Every games screen by name (used by both screen tests).
Map<String, Widget Function(String lang)> get gamesScreens => {
  'games_map': gamesMap,
  'games_start': gamesStart,
  'games_classic': (l) => gamesLevel(l, LevelMode.classic),
  'games_classic_answered': (l) => gamesLevel(l, LevelMode.classic, answered: true),
  'games_classic_wrong': (l) => gamesLevel(l, LevelMode.classic, answered: true),
  'games_speed_tf': (l) => gamesLevel(l, LevelMode.speedTf),
  'games_find_mistake': (l) => gamesLevel(l, LevelMode.findMistake),
  'games_survival': (l) => gamesLevel(l, LevelMode.survival),
  'games_time_attack': (l) => gamesLevel(l, LevelMode.timeAttack),
  'games_boss': (l) => gamesLevel(l, LevelMode.boss),
  'games_result_won': (l) => gamesResult(l),
  'games_result_lost': (l) => gamesResult(l, won: false),
  'games_episode_cards': gamesEpisode,
  'games_flash_cards': gamesCards,
};
