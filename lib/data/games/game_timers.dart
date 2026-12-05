import 'dart:math' as math;

import 'play_question.dart';
import 'world_builder.dart';

/// ONE place for every game timer (GAMES_BRIEF G). Today a formula; later
/// the nightly self-correction (time needed by 80% of the students who
/// answered right) can be fed in through [TimerTable] without touching the
/// screens.
///
/// Rules: the right answer comes first, speed is only a small bonus; a
/// student can always turn the timer off («no timer»).
abstract final class GameTimers {
  /// Speed true/false: fixed (the mode is about speed).
  static const speedTf = 10;

  /// Time attack: the whole game.
  static const timeAttack = Duration(minutes: 2);

  /// Thinking time by kind, before reading time.
  static const _base = {
    'recall': 8,
    'concept': 14,
    'short_calc': 30,
    'boss': 45,
    'document': 30,
  };

  /// Reading speed for the timer: slow on purpose (a 3AS student reading
  /// maths in Arabic), 2.5 words a second.
  static const wordsPerSecond = 2.5;
  /// Founder rule: +5 s for a question with a figure.
  static const figureExtra = 5;
  static const minSeconds = 10, maxSeconds = 120;

  /// Seconds for [q] in [mode]. [smart] = switch p2_smart_timers; off =
  /// the pool's own timer. [table] = learnt times (null today).
  static int seconds(
    PlayQuestion q,
    LevelMode mode, {
    required bool smart,
    TimerTable? table,
  }) {
    if (mode == LevelMode.speedTf) return speedTf;
    if (!smart) return q.poolTimer.clamp(minSeconds, maxSeconds);
    final learnt = table?.secondsFor(q.id);
    if (learnt != null) return learnt.clamp(minSeconds, maxSeconds);
    final base = _base[q.kind] ?? 15;
    final reading = (q.words / wordsPerSecond).ceil();
    final figure = q.hasFigure ? figureExtra : 0;
    // find the mistake: one more sentence to read and judge
    final extra = mode == LevelMode.findMistake ? 5 : 0;
    return (base + reading + figure + extra).clamp(minSeconds, maxSeconds);
  }

  /// Speed bonus: up to +20% of the points when answered right in the
  /// first half of the time; nothing for a wrong answer, nothing without a
  /// timer (never a reason to rush).
  static int speedBonus(int points, int secondsLeft, int total) {
    if (total <= 0 || secondsLeft <= 0) return 0;
    final share = secondsLeft / total;
    if (share < 0.5) return 0;
    return (points * 0.2 * math.min(1, (share - 0.5) * 2)).round();
  }
}

/// Learnt seconds per question id (future server file; empty today).
class TimerTable {
  const TimerTable(this._seconds);
  final Map<String, int> _seconds;
  int? secondsFor(String id) => _seconds[id];
}
