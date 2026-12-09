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

  /// Questions the bot has answered on screen (it answers on its own,
  /// after the delay of its plan; see LevelGameView).
  int botAnswered = 0;

  /// The bot answers question [i] (the current one). Idempotent.
  void botAnswer(int i) {
    if (bot == null) return;
    if (i + 1 > botAnswered) botAnswered = (i + 1).clamp(0, items.length);
  }

  /// Time attack: the bot plays on its own clock ([elapsed] seconds).
  void botClock(double elapsed) {
    final b = bot;
    if (b == null) return;
    botAnswered = b.answeredBy(elapsed).clamp(0, items.length);
  }

  bool botHasAnswered(int i) => botAnswered > i;

  /// The bot's pick (shown option) on question [i].
  int? botPick(int i) {
    final b = bot;
    if (b == null || i >= items.length || !botHasAnswered(i)) return null;
    final it = items[i];
    return b.pickFor(i, correct: it.correct, options: it.kind == ItemKind.trueFalse ? 2 : it.options.length);
  }

  /// Bot's right answers on screen. One question at a time: only the
  /// questions whose answer the student has seen (the bot's score never
  /// hints at the right option). Time attack: its own race.
  int botSoFar() {
    final b = bot;
    if (b == null) return 0;
    final n = mode == LevelMode.timeAttack ? botAnswered : (botAnswered < index ? botAnswered : index);
    return switch (mode) {
      LevelMode.survival => b.survivalScore(n, lives: lives),
      _ => b.scoreAfter(n),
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
