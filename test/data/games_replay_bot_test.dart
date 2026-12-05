import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Founder test of build 1.4.1 (15): «Play again» gave the exact same game,
/// the bot only answered when the timer ended, no bot lines. These tests
/// play the way the phone does (fresh Random per play, last set in prefs).
List<PlayQuestion> pool(int n) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:$i',
      kind: const ['recall', 'concept', 'short_calc'][i % 3],
      level: 1 + i % 3,
      prompt: 'Question $i?',
      options: ['right $i', 'wrong a$i', 'wrong b$i', 'wrong c$i'],
      correct: 0,
      concept: 'c${i % 5}',
    ),
];

LevelSpec level(int n) =>
    LevelSpec(number: 4, planned: LevelMode.classic, mode: LevelMode.classic, pool: pool(n));

void main() {
  group('Play again: a new game every time', () {
    test('pool of 30: two plays in a row share no question (prefs, like the phone)', () async {
      SharedPreferences.setMockInitialValues({});
      final p = GameProgress(await SharedPreferences.getInstance());
      final spec = level(30);
      List<String> play() {
        final qs = drawForPlay(
          spec,
          10,
          seen: p.seen(1),
          lastSet: p.lastSet(1, 'chapter_02:4'),
          random: math.Random(), // the phone: a fresh Random every play
        );
        final ids = [for (final q in qs) q.id];
        p.setLastSet(1, 'chapter_02:4', ids);
        return ids;
      }

      final a = play();
      final b = play();
      final c = play();
      expect(a.length, 10);
      expect(a.toSet().intersection(b.toSet()), isEmpty);
      expect(b.toSet().intersection(c.toSet()), isEmpty);
    });

    test('everything already seen: still never the last set again', () {
      final spec = level(30);
      final all = {for (final q in spec.pool) q.id};
      final first = drawForPlay(spec, 10, seen: all, lastSet: const [], random: math.Random(1));
      final second = drawForPlay(
        spec,
        10,
        seen: all,
        lastSet: [for (final q in first) q.id],
        random: math.Random(1), // even the same random cannot repeat it
      );
      expect({for (final q in first) q.id}.intersection({for (final q in second) q.id}), isEmpty);
    });

    test('small pool (12): as few repeats as possible, never the same order', () {
      final spec = level(12);
      for (var s = 0; s < 30; s++) {
        final first = drawForPlay(spec, 10, seen: const {}, lastSet: const [], random: math.Random(s));
        final ids = [for (final q in first) q.id];
        final second = drawForPlay(spec, 10, seen: ids.toSet(), lastSet: ids, random: math.Random(s));
        final again = [for (final q in second) q.id];
        // 2 questions were not in the last game: both come in
        expect(again.toSet().intersection(ids.toSet()).length, 8);
        expect(again, isNot(ids));
      }
      // pool of 10 for 10: the same questions, but a new order
      final ten = level(10);
      final one = [for (final q in drawForPlay(ten, 10, seen: const {}, lastSet: const [], random: math.Random(3))) q.id];
      final two = [for (final q in drawForPlay(ten, 10, seen: const {}, lastSet: one, random: math.Random(3))) q.id];
      expect(two.toSet(), one.toSet());
      expect(two, isNot(one));
    });

    test('options are shuffled per play, the right answer stays right', () {
      final q = pool(1).single;
      final orders = <String>{};
      for (var s = 0; s < 40; s++) {
        final it = itemsFor([q], LevelMode.classic, s).single;
        expect(it.options.toSet(), q.options.toSet());
        expect(it.options[it.correct], q.options[q.correct]);
        expect(it.optionOrder[it.correct], q.correct);
        orders.add(it.options.join('|'));
      }
      expect(orders.length, greaterThan(5));
    });

    test('first match «Play again»: new order + new options, answers still map to the source', () {
      final base = [
        for (var i = 0; i < 5; i++)
          GameQuestion(
            question: 'Q$i',
            options: ['a$i', 'b$i', 'c$i', 'd$i'],
            correct: 1,
            questionId: 100 + i,
            // shown -> source order from the file
            optionOrder: const [2, 0, 3, 1],
          ),
      ];
      var prev = base;
      for (var s = 0; s < 20; s++) {
        final next = reshuffledRound(base, math.Random(s), previous: prev);
        expect([for (final q in next) q.question], isNot([for (final q in prev) q.question]));
        for (final q in next) {
          final src = base.firstWhere((b) => b.question == q.question);
          expect(q.options[q.correct], src.options[src.correct]);
          // the same shown text still maps to the same source option
          for (var k = 0; k < q.options.length; k++) {
            expect(q.optionOrder![k], src.optionOrder![src.options.indexOf(q.options[k])]);
          }
        }
        prev = next;
      }
    });
  });

  group('the bot answers on its own', () {
    test('35-80% of the time limit, never instant, faster at higher levels', () {
      double mean(int lvl) {
        var sum = 0.0, n = 0;
        for (var s = 0; s < 100; s++) {
          final b = planBot(level: lvl, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: s);
          for (final t in b.seconds) {
            expect(t, inInclusiveRange(20 * botMinShare - 1e-9, 20 * botMaxShare + 1e-9));
            sum += t;
            n++;
          }
        }
        return sum / n;
      }

      expect(mean(90), lessThan(mean(10)));
      // varies per question
      final b = planBot(level: 30, levels: List.filled(10, 2), timers: List.filled(10, 20), seed: 4);
      expect(b.seconds.toSet().length, greaterThan(5));
    });

    test('its score shows only revealed questions; its pick follows its plan', () {
      final items = itemsFor(pool(4), LevelMode.classic, 1);
      const plan = BotPlan(level: 10, right: [true, false, true, true], seconds: [5, 5, 5, 5]);
      final s = GameSession(mode: LevelMode.classic, items: items, timers: List.filled(4, 20), target: 4, bot: plan);
      expect(s.botHasAnswered(0), isFalse);
      s.botAnswer(0);
      expect(s.botHasAnswered(0), isTrue);
      expect(s.botSoFar(), 0, reason: 'no hint before the student answers');
      expect(s.botPick(0), items[0].correct);
      s.answer(items[0].correct);
      expect(s.botSoFar(), 1);
      s.botAnswer(1);
      expect(s.botPick(1), isNot(items[1].correct));
      s.answer(-1);
      expect(s.botSoFar(), 1);
    });

    test('time attack: the bot races on its own clock', () {
      const plan = BotPlan(level: 10, right: [true, true, false, true], seconds: [10, 10, 10, 10]);
      final s = GameSession(
        mode: LevelMode.timeAttack,
        items: itemsFor(pool(4), LevelMode.timeAttack, 1),
        timers: List.filled(4, 0),
        target: 4,
        bot: plan,
      );
      s.botClock(25);
      expect(s.botAnswered, 2);
      expect(s.botSoFar(), 2);
    });
  });

  group('personality', () {
    test('a moment after reveal; never every question', () {
      expect(botMomentFor(studentRight: true, botRight: true, streak: 3, index: 2), BotMoment.streak);
      expect(botMomentFor(studentRight: true, botRight: false, streak: 1, index: 1), BotMoment.botMissed);
      expect(botMomentFor(studentRight: false, botRight: false, streak: 0, index: 1), BotMoment.bothMissed);
      expect(botMomentFor(studentRight: false, botRight: true, streak: 0, index: 1), BotMoment.studentMissed);
      expect(botMomentFor(studentRight: true, botRight: true, streak: 1, index: 1), isNull);
    });

    test('game switches: missing in the config = ON (old cached catalog), false = off', () {
      final none = Phase2Flags.fromConfig(null, null);
      expect((none.botPersonality, none.gameModes, none.smartTimers), (true, true, true));
      expect(Phase2Flags.fromConfig(const {}, 'u').botPersonality, isTrue);
      expect(Phase2Flags.fromConfig(const {'p2_bot_personality': true}, 'u').botPersonality, isTrue);
      expect(Phase2Flags.fromConfig(const {'p2_bot_personality': false}, 'u').botPersonality, isFalse);
      // the others keep «missing = off»
      expect(Phase2Flags.fromConfig(null, null).worldMap, isFalse);
    });
  });
}
