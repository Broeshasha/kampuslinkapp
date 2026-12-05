import 'game_bot.dart';
import 'game_timers.dart';
import 'world_builder.dart';

/// The rules of one game, without any screen (tested on its own).
class GameSession {
  GameSession({
    required this.mode,
    required this.items,
    required this.timers,
    required this.target,
    this.bot,
    this.seenBefore = const {},
    this.lives = 3,
  }) : assert(timers.length == items.length);

  final LevelMode mode;
  final List<GameItem> items;

  /// Seconds per item; 0 = no timer (the «no timer» option, time attack).
  final List<int> timers;

  /// Right answers that make 100% (stars): the game length; in survival
  /// and time attack the length chosen.
  final int target;
  final BotPlan? bot;

  /// Questions already seen before this game: they give a quarter of the
  /// points (full points only the first time, anti-cramming E).
  final Set<String> seenBefore;
  final int lives;

  final List<int> answers = [];
  final List<int> gained = [];
  bool _clockOut = false;

  int get index => answers.length;
  GameItem? get current => over ? null : items[index];
  int get right => [
    for (var i = 0; i < answers.length; i++)
      if (answers[i] == items[i].correct) 1,
  ].length;
  int get mistakes => answers.length - right;
  int get points => gained.fold(0, (a, b) => a + b);
  int get livesLeft => (lives - mistakes).clamp(0, lives);

  bool get over =>
      index >= items.length ||
      (mode == LevelMode.survival && mistakes >= lives) ||
      (mode == LevelMode.timeAttack && _clockOut);

  /// Time attack: the 2 minutes are over.
  void clockOut() => _clockOut = true;

  /// [choice] = shown option (-1 = time up). Returns true when right.
  bool answer(int choice, {int secondsLeft = 0}) {
    final item = current;
    if (item == null) return false;
    answers.add(choice);
    final ok = choice == item.correct;
    var p = 0;
    if (ok) {
      final base = item.source.points;
      p = seenBefore.contains(item.source.id) ? base ~/ 4 : base;
      p += GameTimers.speedBonus(p, secondsLeft, timers[index - 1]);
    }
    gained.add(p);
    return ok;
  }

  /// Bot's right answers so far (questions the student has reached).
  int botSoFar() {
    final b = bot;
    if (b == null) return 0;
    return switch (mode) {
      LevelMode.survival => b.survivalScore(index, lives: lives),
      _ => b.scoreAfter(index),
    };
  }

  /// Bot's final score, fixed by its plan (never adjusted).
  int botFinal() {
    final b = bot;
    if (b == null) return 0;
    return switch (mode) {
      LevelMode.survival => b.survivalScore(items.length, lives: lives),
      LevelMode.timeAttack => b.timeAttackScore(GameTimers.timeAttack),
      _ => b.scoreAfter(items.length),
    };
  }

  /// true win, false loss, null draw / no bot.
  bool? get won {
    if (bot == null) return null;
    final b = botFinal();
    return right == b ? null : right > b;
  }
}
