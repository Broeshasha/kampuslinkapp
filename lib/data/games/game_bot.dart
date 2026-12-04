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

/// The bot's whole game, fixed before the first question.
class BotPlan {
  const BotPlan({required this.level, required this.right, required this.seconds});

  final int level;

  /// Per question: right or not, and seconds it "takes".
  final List<bool> right;
  final List<double> seconds;

  /// Right answers among the first [n] questions.
  int scoreAfter(int n) => right.take(n).where((r) => r).length;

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
  final pace = 0.85 - 0.55 * (level.clamp(1, 100) - 1) / 99; // share of the timer
  final right = <bool>[];
  final secs = <double>[];
  for (var i = 0; i < levels.length; i++) {
    final p = (acc - 0.08 * (levels[i] - 2)).clamp(0.05, 0.98);
    right.add(r.nextDouble() < p);
    final t = i < timers.length ? timers[i] : 20;
    secs.add(math.max(2, t * pace * (0.7 + 0.6 * r.nextDouble())));
  }
  return BotPlan(level: level, right: right, seconds: secs);
}
