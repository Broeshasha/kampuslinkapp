import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/figure_check.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/game_timers.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small fake chapter pool: [n] questions of every kind and level.
List<PlayQuestion> fakePool(int n, {int bac = 4}) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:$i',
      kind: i < bac ? 'boss' : const ['recall', 'concept', 'short_calc'][i % 3],
      level: i < bac ? 3 : 1 + i % 3,
      prompt: 'Question $i about cells?',
      options: ['right $i', 'wrong a$i', 'wrong b$i', 'wrong c$i'],
      correct: 0,
      solution: 'because $i',
      chapterRef: 'chapter_02',
      bacYear: i < bac ? 2016 + i : null,
      concept: 'c${i % 5}',
    ),
];

World world(List<PlayQuestion> qs, {int seed = 42}) =>
    buildWorld(chapterRef: 'chapter_02', number: 2, title: 'Enzymes', questions: qs, seed: seed);

void main() {
  group('duel pool entries', () {
    test('reads a reviewed entry and drops the others', () {
      final e = DuelEntry.fromJson({
        'bac': 2017, 'chapter_ref': 'chapter_02', 'correct': 0, 'duel_ok': true, 'id': 'q:5320',
        'kind': 'boss', 'lesson_id': 458, 'level': 3, 'options': 4, 'points': 250,
        'question_id': 5320, 'src': 'quiz', 'timer': 60,
      })!;
      expect((e.kind, e.bac, e.questionId, e.timer, e.points), ('boss', 2017, 5320, 60, 250));
      expect(DuelEntry.fromJson({'id': 'x', 'src': 'quiz', 'duel_ok': false}), isNull);
      final back = ModulePools.fromJson({
        'path': 'p',
        'chapters': {'chapter_02': [e.toJson()]},
      });
      expect(back.chapters['chapter_02']!.single.questionId, 5320);
    });
  });

  group('levels from a pool', () {
    test('10 levels following the plan, boss = real bac items only', () {
      final w = world(fakePool(60));
      expect(w.levels.length, 10);
      expect([for (final l in w.levels) l.mode], worldPlan);
      final boss = w.levels.last;
      expect(boss.pool, isNotEmpty);
      expect(boss.pool.every((q) => q.bacYear != null || q.kind == 'boss'), isTrue);
      for (final l in w.levels) {
        expect(l.pool.length, lessThanOrEqualTo(levelPoolMax));
        expect(l.pool.every((q) => q.chapterRef == 'chapter_02'), isTrue);
      }
    });

    test('same seed = same levels; another seed = another order', () {
      final a = world(fakePool(60), seed: 1);
      final b = world(fakePool(60), seed: 1);
      final c = world(fakePool(60), seed: 2);
      expect([for (final q in a.levels[3].pool) q.id], [for (final q in b.levels[3].pool) q.id]);
      expect([for (final q in a.levels[3].pool) q.id], isNot([for (final q in c.levels[3].pool) q.id]));
    });

    test('no bac items: the boss becomes a classic level (noted)', () {
      final w = world(fakePool(40, bac: 0));
      expect(w.levels.last.mode, LevelMode.classic);
      expect(w.levels.last.planned, LevelMode.boss);
      expect(w.levels.last.note, contains('boss'));
    });

    test('2-option items only: find the mistake becomes classic', () {
      final two = [
        for (final q in fakePool(30, bac: 0))
          PlayQuestion(id: q.id, kind: q.kind, level: q.level, prompt: q.prompt, options: q.options.take(2).toList(), correct: 0),
      ];
      expect(world(two).levels[5].mode, LevelMode.classic);
    });

    test('broken or figure questions are never used', () {
      final bad = [
        ...fakePool(20, bac: 0),
        const PlayQuestion(id: 'fig', kind: 'recall', level: 1, prompt: 'p', options: ['a', 'b'], correct: 0, hasFigure: true),
        const PlayQuestion(id: 'dup', kind: 'recall', level: 1, prompt: 'p', options: ['a', 'a'], correct: 0),
        const PlayQuestion(id: 'out', kind: 'recall', level: 1, prompt: 'p', options: ['a', 'b'], correct: 5),
      ];
      final ids = {for (final l in world(bad).levels) for (final q in l.pool) q.id};
      expect(ids.intersection({'fig', 'dup', 'out'}), isEmpty);
    });

    test('draw: unseen first (anti-cramming), 10 of ~30', () {
      final w = world(fakePool(60));
      final level = w.levels[3];
      final seen = {for (final q in level.pool.take(25)) q.id};
      final draw = drawQuestions(level, 10, seen: seen, seed: 9);
      expect(draw.length, 10);
      final unseen = level.pool.where((q) => !seen.contains(q.id)).length;
      expect(draw.where((q) => !seen.contains(q.id)).length, unseen.clamp(0, 10));
      // deterministic
      expect([for (final q in drawQuestions(level, 10, seen: seen, seed: 9)) q.id], [for (final q in draw) q.id]);
    });

    test('bac exercise draws only real bac items', () {
      final w = world(fakePool(60, bac: 6));
      final d = drawQuestions(w.levels.last, 10, seen: const {}, seed: 1, bacOnly: true);
      expect(d.every((q) => q.bacYear != null), isTrue);
    });

    test('modes off: every level plays classic, boss keeps its bac items', () {
      expect(playedMode(LevelMode.speedTf, modesOn: false), LevelMode.classic);
      expect(playedMode(LevelMode.boss, modesOn: false), LevelMode.boss);
      expect(playedMode(LevelMode.survival, modesOn: true), LevelMode.survival);
    });
  });

  group('honest derived items', () {
    final q = fakePool(10, bac: 0)[5];

    test('true/false: true iff the shown option is the correct one', () {
      for (var s = 0; s < 50; s++) {
        final it = trueFalseOf(q, math.Random(s));
        expect(q.options, contains(it.claim));
        expect(it.correct == 0, it.claim == q.options[q.correct]);
      }
    });

    test('find the mistake: the proposed answer is always wrong', () {
      for (var s = 0; s < 50; s++) {
        final it = fixMistakeOf(q, math.Random(s));
        expect(it.claim, isNot(q.options[q.correct]));
        expect(it.options, isNot(contains(it.claim)));
        expect(it.options[it.correct], q.options[q.correct]);
      }
    });

    test('options are shuffled but the right one stays right', () {
      final it = mcqOf(q, math.Random(3));
      expect(it.options.toSet(), q.options.toSet());
      expect(it.options[it.correct], q.options[q.correct]);
    });
  });

  group('bot', () {
    test('seeded before the game: same seed = same answers and times', () {
      BotPlan plan() => planBot(level: 30, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: 5);
      expect(plan().right, plan().right);
      expect(plan().seconds, plan().seconds);
    });

    test('stronger by level', () {
      int total(int level) => [
        for (var s = 0; s < 200; s++)
          planBot(level: level, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: s).scoreAfter(10),
      ].fold(0, (a, b) => a + b);
      expect(total(80), greaterThan(total(40)));
      expect(total(40), greaterThan(total(5)));
      expect(GameBot.accuracy(1), closeTo(0.30, 1e-9));
      expect(GameBot.accuracy(100), closeTo(0.95, 1e-9));
      expect(GameBot.tier(100), BotTier.legend);
    });

    test('suggested level gives the student about 60% wins', () {
      for (final acc in [0.5, 0.65, 0.8]) {
        final level = GameBot.suggest(studentAccuracy: acc, recentWins: const []);
        final r = math.Random(1);
        var wins = 0;
        const games = 2000;
        for (var g = 0; g < games; g++) {
          final student = List.generate(10, (_) => r.nextDouble() < acc).where((x) => x).length;
          final bot = planBot(level: level, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: g).scoreAfter(10);
          if (student > bot) wins++;
        }
        expect(wins / games, inInclusiveRange(0.48, 0.72), reason: 'accuracy $acc -> level $level');
      }
      expect(GameBot.suggest(studentAccuracy: 0.99, recentWins: const []), lessThan(100));
    });

    test('survival and time attack scores come from the same plan', () {
      const p = BotPlan(level: 10, right: [true, false, true, false, false, true], seconds: [50, 50, 50, 50, 50, 50]);
      expect(p.survivalScore(6), 2);
      expect(p.timeAttackScore(const Duration(minutes: 2)), 1);
    });
  });

  group('stars', () {
    test('thresholds 50 / 70 / 90%', () {
      expect([starsFor(4, 10), starsFor(5, 10), starsFor(7, 10), starsFor(9, 10)], [0, 1, 2, 3]);
    });

    test('3rd star only on another day', () {
      final day1 = applyGame(const LevelRecord(), earned: 3, sharePct: 100, today: '2026-12-09');
      expect(day1.record.stars, 2);
      expect(day1.thirdStarWaits, isTrue);
      final sameDay = applyGame(day1.record, earned: 3, sharePct: 100, today: '2026-12-09');
      expect(sameDay.record.stars, 2);
      final day2 = applyGame(sameDay.record, earned: 3, sharePct: 100, today: '2026-12-10');
      expect(day2.record.stars, 3);
      expect(day2.gained, 1);
      // a worse game never takes stars away
      expect(applyGame(day2.record, earned: 0, sharePct: 0, today: '2026-12-11').record.stars, 3);
    });

    test('progress saved on the phone (stars, seen ids, last level, skill)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final p = GameProgress(prefs, now: () => DateTime(2026, 12, 9));
      const last = LastPlayed(moduleId: 3001, chapterRef: 'chapter_02', level: 1, worldNumber: 2, worldTitle: 'Enzymes', subject: 'svt');
      final out = await p.saveGame(
        moduleId: 3001, chapterRef: 'chapter_02', level: 1, right: 8, total: 10,
        seenIds: ['q:1', 'q:2'], last: last, won: true,
      );
      expect(out.record.stars, 2);
      expect(p.level(3001, 'chapter_02', 1).stars, 2);
      expect(p.seen(3001), {'q:1', 'q:2'});
      expect(p.last?.worldTitle, 'Enzymes');
      expect(p.recentWins, [true]);
      expect(p.seed, p.seed);
    });
  });

  group('figures (readable on 360x640)', () {
    Map<String, dynamic> svg(String s) => {'asset': {'type': 'svg', 'svg': s}};
    const ok = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 240 120'><text font-size='11'>t (s)</text></svg>";

    test('svg: fonts scaled by 328/W >= 10 dp and height <= 300 dp', () {
      // 11 * 328/240 = 15.0 dp; 120 * 328/240 = 164 dp
      expect(figureReadable(svg(ok)), isTrue);
      // 7 * 328/240 = 9.6 dp: too small
      expect(figureReadable(svg(ok.replaceAll("font-size='11'", "font-size='7'"))), isFalse);
      // CSS style too
      expect(figureReadable(svg("<svg viewBox='0 0 240 120'><text style='font-size:6px'>x</text></svg>")), isFalse);
      // 240 x 240 -> 328 dp high: too tall
      expect(figureReadable(svg(ok.replaceAll('0 0 240 120', '0 0 240 240'))), isFalse);
      // no text at all: only the height counts
      expect(figureReadable(svg("<svg viewBox='0 0 400 200'><path d='M0 0L10 10'/></svg>")), isTrue);
      // width/height attributes when there is no viewBox
      expect(figureReadable(svg("<svg width='240' height='120'><text font-size='12'>a</text></svg>")), isTrue);
    });

    test('cannot be measured = not readable', () {
      expect(figureReadable(svg("<svg><text font-size='12'>a</text></svg>")), isFalse); // no size
      expect(figureReadable(svg("<svg viewBox='0 0 240 120'><text>a</text></svg>")), isFalse); // text, no font size
      expect(figureReadable(svg("<svg viewBox='0 0 240 120'><text font-size='1.2em'>a</text></svg>")), isFalse);
      expect(figureReadable(null), isFalse);
      expect(figureReadable(const {'asset': {'type': 'gif'}}), isFalse);
    });

    test('raster: width >= 600 px and height/width <= 0.92', () {
      Map<String, dynamic> png(num w, num h) => {'asset': {'type': 'png', 'width': w, 'height': h}};
      expect(figureReadable(png(800, 600)), isTrue);
      expect(figureReadable(png(500, 300)), isFalse);
      expect(figureReadable(png(800, 800)), isFalse);
      expect(figureReadable(const {'asset': {'type': 'webp'}}), isFalse);
    });

    test('games keep readable SVG figures, drop the others and option figures', () {
      PlayQuestion q(Map<String, dynamic>? f, {bool opt = false}) => PlayQuestion(
        id: 'f', kind: 'concept', level: 2, prompt: 'Read the graph', options: const ['a', 'b'],
        correct: 0, hasFigure: f != null || opt, figure: f, optionFigures: opt,
      );
      expect(playable(q(svg(ok))), isTrue);
      expect(playable(q(svg(ok.replaceAll("font-size='11'", "font-size='5'")))), isFalse);
      expect(playable(q(null, opt: true)), isFalse);
      // readable photo, but the game draws SVG only for now
      expect(playable(q(const {'asset': {'type': 'png', 'width': 900, 'height': 600}})), isFalse);
      expect(figureHeightAt(svg(ok), 328), closeTo(164, 0.01));
    });
  });

  group('timers', () {
    const short = PlayQuestion(id: 'a', kind: 'recall', level: 1, prompt: 'Where?', options: ['here', 'there'], correct: 0, poolTimer: 10);
    final long = PlayQuestion(
      id: 'b', kind: 'short_calc', level: 2, prompt: List.filled(60, 'word').join(' '),
      options: const ['1', '2', '3'], correct: 0, poolTimer: 30, hasFigure: true,
    );

    test('kind + reading time + figure', () {
      final a = GameTimers.seconds(short, LevelMode.classic, smart: true);
      final b = GameTimers.seconds(long, LevelMode.classic, smart: true);
      expect(a, greaterThanOrEqualTo(GameTimers.minSeconds));
      expect(b, greaterThan(a));
      expect(b, 30 + (63 / 2.5).ceil() + GameTimers.figureExtra);
      expect(GameTimers.figureExtra, 5); // founder rule: +5 s with a figure
    });

    test('speed true/false 10 s; switch off = the pool timer; learnt table wins', () {
      expect(GameTimers.seconds(long, LevelMode.speedTf, smart: true), 10);
      expect(GameTimers.seconds(long, LevelMode.classic, smart: false), 30);
      expect(GameTimers.seconds(short, LevelMode.classic, smart: true, table: const TimerTable({'a': 17})), 17);
    });

    test('speed is only a bonus', () {
      expect(GameTimers.speedBonus(100, 2, 20), 0);
      expect(GameTimers.speedBonus(100, 20, 20), 20);
      expect(GameTimers.speedBonus(100, 0, 0), 0);
    });
  });

  group('game rules', () {
    List<GameItem> items(int n) => itemsFor(fakePool(n + 4).skip(4).toList(), LevelMode.classic, 1);

    test('full points only the first time a question is seen', () {
      final its = items(2);
      final s = GameSession(
        mode: LevelMode.classic, items: its, timers: const [0, 0], target: 2,
        seenBefore: {its[1].source.id},
      );
      s.answer(its[0].correct);
      s.answer(its[1].correct);
      expect(s.gained, [100, 25]);
    });

    test('survival ends at the 3rd mistake', () {
      final its = items(10);
      final s = GameSession(mode: LevelMode.survival, items: its, timers: List.filled(10, 0), target: 10);
      for (var i = 0; i < 3; i++) {
        s.answer((its[s.index].correct + 1) % its[s.index].options.length);
      }
      expect(s.over, isTrue);
      expect(s.livesLeft, 0);
    });

    test('time attack ends when the clock is out; bot score fixed by its plan', () {
      final its = items(10);
      final bot = planBot(level: 50, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: 3);
      final s = GameSession(mode: LevelMode.timeAttack, items: its, timers: List.filled(10, 0), target: 10, bot: bot);
      final before = s.botFinal();
      s.answer(its[0].correct);
      s.clockOut();
      expect(s.over, isTrue);
      expect(s.botFinal(), before);
    });
  });
}
