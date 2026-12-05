import 'dart:math' as math;

/// «Fhemt bot · level N» (GAMES_BRIEF D). Always labelled as a bot. Its
/// answers and times are drawn BEFORE the game from its level and a seed,
/// and are never changed during the game.
abstract final class GameBot {
  static const minLevel = 1, maxLevel = 100;

  /// Chance of a right answer on a medium question: 30% at level 1, 95% at
  /// level 100 ("Bac Legend").
  static double accuracy(int level) {
    final l = level.clamp(minLevel, maxLevel);
    return 0.30 + 0.65 * (l - 1) / (maxLevel - minLevel);
  }

  /// Personality tier (short fixed lines per tier, see games_strings).
  static BotTier tier(int level) => switch (level) {
    >= 100 => BotTier.legend,
    >= 81 => BotTier.expert,
    >= 51 => BotTier.sharp,
    >= 21 => BotTier.steady,
    _ => BotTier.rookie,
  };

  /// The level to SUGGEST so the student wins about 60% of games: a bit
  /// under the student's recent accuracy, nudged by the recent results.
  /// The student can always pick another level.
  static int suggest({required double studentAccuracy, required List<bool> recentWins}) {
    var target = studentAccuracy - 0.08;
    if (recentWins.length >= 3) {
      final rate = recentWins.where((w) => w).length / recentWins.length;
      if (rate > 0.7) target += 0.05;
      if (rate < 0.5) target -= 0.05;
    }
    final level = ((target - 0.30) / 0.65 * (maxLevel - minLevel)).round() + 1;
    return level.clamp(minLevel, maxLevel - 1); // 100 is chosen, never suggested
  }
}

enum BotTier { rookie, steady, sharp, expert, legend }

/// What just happened, for the bot's short line + emoji (never mocking).
enum BotMoment { streak, studentRight, botMissed, bothMissed, studentMissed }

/// The moment after a question is revealed: [studentRight], the bot's
/// answer ([botRight]) and the student's run of right answers ([streak]).
/// null = the bot says nothing this time (not after every question).
BotMoment? botMomentFor({
  required bool studentRight,
  required bool? botRight,
  required int streak,
  required int index,
}) {
  if (studentRight && streak >= 3 && streak % 3 == 0) return BotMoment.streak;
  if (botRight == false && studentRight) return BotMoment.botMissed;
  if (botRight == false && !studentRight) return BotMoment.bothMissed;
  if (!studentRight) return BotMoment.studentMissed;
  // a plain right answer: a clap now and then, not every time
  return index.isEven ? BotMoment.studentRight : null;
}

/// The bot's whole game, fixed before the first question.
class BotPlan {
  const BotPlan({required this.level, required this.right, required this.seconds});

  final int level;

  /// Per question: right or not, and seconds it "takes".
  final List<bool> right;
  final List<double> seconds;

  /// Right answers among the first [n] questions.
  int scoreAfter(int n) => right.take(n).where((r) => r).length;

  /// The shown option the bot picks on question [i] (fixed by its plan):
  /// the right one when [right], else one of the wrong ones.
  int pickFor(int i, {required int correct, required int options}) {
    if (i >= right.length || right[i] || options < 2) return correct;
    final wrong = [
      for (var k = 0; k < options; k++)
        if (k != correct) k,
    ];
    return wrong[(i * 7 + level) % wrong.length];
  }

  /// Questions the bot has answered after [elapsed] seconds of a time
  /// attack (it plays on its own clock).
  int answeredBy(double elapsed) {
    var t = 0.0, n = 0;
    for (final s in seconds) {
      t += s;
      if (t > elapsed) break;
      n++;
    }
    return n;
  }

  /// Survival: right answers before its 3rd mistake (among [n] questions).
  int survivalScore(int n, {int lives = 3}) {
    var mistakes = 0, score = 0;
    for (final r in right.take(n)) {
      if (r) {
        score++;
      } else if (++mistakes >= lives) {
        break;
      }
    }
    return score;
  }

  /// Time attack: right answers it gives within [limit].
  int timeAttackScore(Duration limit) {
    var t = 0.0, score = 0;
    for (var i = 0; i < right.length; i++) {
      t += seconds[i];
      if (t > limit.inMilliseconds / 1000) break;
      if (right[i]) score++;
    }
    return score;
  }
}

/// Share of the question's time the bot takes: 35%..80%, faster at higher
/// levels, different on every question (a human-like pace, never instant).
const botMinShare = 0.35, botMaxShare = 0.80;

/// Draws the bot's answers: harder questions (pool level 1..3) are a bit
/// harder for it too; faster at higher levels. [timers] = seconds allowed
/// per question; [levels] = each question's pool level.
BotPlan planBot({
  required int level,
  required List<int> levels,
  required List<int> timers,
  required int seed,
}) {
  final r = math.Random(seed);
  final acc = GameBot.accuracy(level);
  // 0.72 of the timer at level 1 .. 0.43 at level 100, +-0.08 per question
  final pace = 0.72 - 0.29 * (level.clamp(1, 100) - 1) / 99;
  final right = <bool>[];
  final secs = <double>[];
  for (var i = 0; i < levels.length; i++) {
    final p = (acc - 0.08 * (levels[i] - 2)).clamp(0.05, 0.98);
    right.add(r.nextDouble() < p);
    final t = i < timers.length && timers[i] > 0 ? timers[i] : 20;
    final share = (pace + (r.nextDouble() - 0.5) * 0.16).clamp(botMinShare, botMaxShare);
    secs.add(math.max(1.5, t * share));
  }
  return BotPlan(level: level, right: right, seconds: secs);
}
