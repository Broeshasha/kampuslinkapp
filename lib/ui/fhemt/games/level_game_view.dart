import 'package:kampuslink/ui/fhemt/motion.dart' show WrongShake;
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../data/games/figure_check.dart';
import '../../../data/games/game_bot.dart';
import '../../../data/games/game_session.dart';
import '../../../data/games/game_timers.dart';
import '../../../data/games/world_builder.dart';
import '../../../render/compact_figure.dart';
import '../../../render/math_text.dart';
import '../core/core_loop.dart' show GameFeedback, contentDirection;
import '../fhemt_strings.dart';
import '../games_strings.dart';
import '../look.dart';
import '../report_button.dart';
import '../skeleton.dart' show BotLabel;
import '../tokens.dart';
import 'robot.dart';

/// One level game (every mode). The bot's answers are in [GameSession.bot],
/// fixed before the first question. The bot answers ON ITS OWN after the
/// delay of its plan (35-80% of the question's time, by level), visibly
/// («Bot answered»); its pick is shown with the solution. When the student
/// answers first, the bot answers at once (its pick was fixed before).
class LevelGameView extends StatefulWidget {
  const LevelGameView({
    super.key,
    required this.session,
    required this.accent,
    required this.onFinished,
    this.botName,
    this.botLevel = 1,
    this.botLine,
    this.botTalks = false,
    this.respectful = false,
    this.onLeave,
    this.onReport,
  });

  /// «⋯ / Report a mistake» on the question shown (null = no entry).
  final ValueChanged<GameItem>? onReport;

  final GameSession session;
  final Color accent;
  final ValueChanged<GameSession> onFinished;

  /// «Fhemt bot · level N» (null = no bot in this game).
  final String? botName;
  final int botLevel;

  /// The bot's hello (null = quiet bot or switch off).
  final String? botLine;

  /// Bot lines + emoji reactions during the game (p2_bot_personality on
  /// and not «quiet bot»). [respectful] = Islamic studies / history.
  final bool botTalks, respectful;
  final VoidCallback? onLeave;

  @override
  State<LevelGameView> createState() => _LevelGameViewState();
}

class _LevelGameViewState extends State<LevelGameView> {
  GameSession get _s => widget.session;
  Timer? _tick, _advance, _botTimer;
  late String? _line = widget.botLine;
  String? _emoji;
  int _streak = 0;
  int _left = 0;
  int _clock = GameTimers.timeAttack.inSeconds;
  bool _feedback = false;
  int? _picked;

  bool get _timeAttack => _s.mode == LevelMode.timeAttack;
  bool get _fast => _s.mode == LevelMode.speedTf || _timeAttack;
  int get _total => _s.index < _s.timers.length ? _s.timers[_s.index] : 0;

  @override
  void initState() {
    super.initState();
    _startQuestion();
    if (_timeAttack) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
    }
  }

  void _startQuestion() {
    _left = _total;
    if (!_timeAttack) {
      _tick?.cancel();
      if (_total > 0) {
        _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
      }
    }
    _scheduleBot();
  }

  /// The bot answers the current question by itself after its delay.
  void _scheduleBot() {
    _botTimer?.cancel();
    final b = _s.bot;
    final i = _s.index;
    if (b == null || _timeAttack || _s.over || i >= b.seconds.length || _s.botHasAnswered(i)) return;
    _botTimer = Timer(Duration(milliseconds: (b.seconds[i] * 1000).round()), () {
      if (!mounted || _feedback || _s.index != i) return;
      setState(() => _s.botAnswer(i));
    });
  }

  void _second() {
    if (!mounted) return;
    if (_timeAttack) {
      setState(() {
        _clock--;
        _s.botClock((GameTimers.timeAttack.inSeconds - _clock).toDouble());
      });
      if (_clock <= 0) {
        _tick?.cancel();
        _s.clockOut();
        _finish();
      }
      return;
    }
    if (_feedback) return;
    if (_left <= 1) {
      _answer(-1);
    } else {
      setState(() => _left--);
    }
  }

  void _answer(int choice) {
    if (_feedback || _s.over) return;
    if (!_timeAttack) _tick?.cancel();
    _botTimer?.cancel();
    final i = _s.index;
    final b = _s.bot;
    // the student was faster: the bot gives its (pre-decided) answer now
    if (b != null && !_timeAttack) _s.botAnswer(i);
    final ok = _s.answer(choice, secondsLeft: _left);
    ok ? GameFeedback.right() : GameFeedback.wrong();
    _streak = ok ? _streak + 1 : 0;
    final moment = !widget.botTalks || b == null
        ? null
        : botMomentFor(
            studentRight: ok,
            botRight: _timeAttack || i >= b.right.length ? null : b.right[i],
            streak: _streak,
            index: i,
          );
    final g = GamesStrings.of(context);
    setState(() {
      _feedback = true;
      _picked = choice;
      _emoji = moment == null ? null : GamesStrings.botEmoji(moment);
      // fast modes: no time to read a line, the emoji only
      _line = moment == null || _fast ? null : g.botInGame(moment, respectful: widget.respectful);
    });
    if (_fast) {
      _advance = Timer(Duration(milliseconds: ok ? 600 : 1400), _next);
    }
  }

  void _next() {
    if (!mounted) return;
    _advance?.cancel();
    if (_s.over) {
      _finish();
      return;
    }
    setState(() {
      _feedback = false;
      _picked = null;
      _line = null;
      _emoji = null;
    });
    _startQuestion();
  }

  bool _done = false;
  void _finish() {
    if (_done) return;
    _done = true;
    _tick?.cancel();
    _advance?.cancel();
    _botTimer?.cancel();
    widget.onFinished(_s);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _advance?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final a = widget.accent;
    final top = MediaQuery.paddingOf(context).top;
    // the item on screen: the one just answered while its feedback shows
    final i = _feedback ? _s.index - 1 : _s.index;
    if (i < 0 || i >= _s.items.length) return const SizedBox.shrink();
    final item = _s.items[i];
    final right = _picked == item.correct;
    return AccentWash(
      accent: a,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top + KSpace.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
            child: Row(
              children: [
                IconButton(
                  tooltip: g.leave,
                  onPressed: widget.onLeave,
                  icon: const Icon(Icons.close_rounded),
                ),
                Expanded(child: _Progress(session: _s, current: i)),
                const SizedBox(width: KSpace.sm),
                if (_timeAttack)
                  _Clock(seconds: _clock, color: fc.text)
                else if (_total > 0)
                  _Ring(left: _left, total: _total, done: _feedback)
                else
                  Tooltip(message: g.noTimer, child: Icon(Icons.timer_off_outlined, color: fc.textSoft)),
                const SizedBox(width: KSpace.sm),
              ],
            ),
          ),
          if (widget.botName != null)
            _VersusBar(
              you: _s.right,
              bot: _s.botSoFar(),
              botName: widget.botName!,
              botLevel: widget.botLevel,
              accent: a,
              // one question at a time: «thinking…» then «answered»
              status: _timeAttack || _feedback
                  ? null
                  : _s.botHasAnswered(i)
                  ? g.botAnswered
                  : g.botThinking,
              answered: !_timeAttack && !_feedback && _s.botHasAnswered(i),
              emoji: _emoji,
            ),
          if (_s.mode == LevelMode.survival)
            Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.xs, KSpace.lg, 0),
              child: Row(
                children: [
                  for (var h = 0; h < _s.lives; h++)
                    Icon(
                      h < _s.livesLeft ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      size: 20,
                      color: fc.wrong,
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(g.livesLeft(_s.livesLeft), style: FType.caption.copyWith(color: fc.textSoft)),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, KSpace.lg),
              children: [
                if (_line != null && widget.botName != null)
                  _BotBubble(text: _line!, level: widget.botLevel),
                Row(
                  children: [
                    // one progress sign: the dashes at the top; the count
                    // only when the dashes are replaced (long sessions)
                    if (_s.items.length > 15)
                      Text('${i + 1}/${_s.items.length}', style: FType.number(13, color: fc.textSoft)),
                    const Spacer(),
                    if (item.source.bacYear != null)
                      Flexible(
                        child: Text(
                          FhemtStrings.of(context).bacYear(item.source.bacYear!),
                          style: FType.caption.copyWith(color: fc.textSoft),
                        ),
                      ),
                    if (widget.onReport != null)
                      ReportMistakeButton(onReport: () => widget.onReport!(item)),
                  ],
                ),
                const SizedBox(height: KSpace.sm),
                // founder rule: figure on top, question below, tap = zoom
                // (pinch); only figures that passed figureReadable()
                if (item.source.figure != null) ...[
                  LayoutBuilder(
                    builder: (context, box) => CompactFigure(
                      figure: item.source.figure!,
                      language: contentDirection(item.prompt) == TextDirection.rtl ? 'ar' : 'en',
                      height: (figureHeightAt(item.source.figure, box.maxWidth) ?? 180).clamp(80.0, figureMaxHeight),
                    ),
                  ),
                  const SizedBox(height: KSpace.sm),
                ],
                Directionality(
                  textDirection: contentDirection(item.prompt),
                  child: MathText(item.prompt, shrinkMath: true, style: FType.headline.copyWith(color: fc.text)),
                ),
                if (item.kind != ItemKind.mcq) ...[
                  const SizedBox(height: KSpace.md),
                  _Claim(item: item, accent: a),
                ],
                const SizedBox(height: KSpace.lg),
                if (item.kind == ItemKind.trueFalse)
                  Row(
                    children: [
                      for (final (k, label, icon) in [
                        (0, g.trueLabel, Icons.check_rounded),
                        (1, g.falseLabel, Icons.close_rounded),
                      ]) ...[
                        if (k == 1) const SizedBox(width: KSpace.sm),
                        Expanded(
                          child: _OptionTile(
                            label: label,
                            icon: icon,
                            state: _state(k, item.correct),
                            bot: _feedback && _s.botPick(i) == k,
                            onTap: () => _answer(k),
                          ),
                        ),
                      ],
                    ],
                  )
                else
                  for (var k = 0; k < item.options.length; k++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: KSpace.sm),
                      child: Directionality(
                        textDirection: contentDirection(item.prompt),
                        child: _OptionTile(
                          label: item.options[k],
                          letter: String.fromCharCode(0x41 + k),
                          state: _state(k, item.correct),
                          bot: _feedback && _s.botPick(i) == k,
                          onTap: () => _answer(k),
                        ),
                      ),
                    ),
                if (_feedback) ...[
                  const SizedBox(height: KSpace.sm),
                  _Feedback(
                    right: right,
                    timeUp: _picked == -1,
                    rightAnswer: item.kind == ItemKind.mcq ? null : item.rightAnswer,
                    solution: _fast ? '' : item.solution,
                  ),
                ],
              ],
            ),
          ),
          if (_feedback && !_fast)
            Padding(
              padding: EdgeInsets.fromLTRB(
                KSpace.lg,
                0,
                KSpace.lg,
                KSpace.lg + MediaQuery.paddingOf(context).bottom,
              ),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(a),
                  foregroundColor: FhemtColors.onMain,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _next,
                child: Text(_s.over ? g.seeResult : g.next),
              ),
            ),
        ],
      ),
    );
  }

  _Opt _state(int k, int correct) {
    if (!_feedback) return _Opt.open;
    if (k == correct) return _Opt.right;
    if (k == _picked) return _Opt.wrong;
    return _Opt.dim;
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.session, required this.current});

  final GameSession session;
  final int current;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final n = session.items.length;
    if (n > 15) {
      return Text(
        '${session.right} ✓',
        textAlign: TextAlign.center,
        style: FType.number(16, color: fc.text),
      );
    }
    // the only progress sign: screen readers still hear "3/10"
    return Semantics(
      label: '${current + 1}/$n',
      child: Row(
        children: [
          for (var i = 0; i < n; i++)
          Expanded(
            child: Container(
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: i < session.answers.length
                    ? (session.answers[i] == session.items[i].correct ? fc.success : fc.wrong)
                    : i == current
                    ? fc.text
                    : fc.surfaceSunken,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.left, required this.total, required this.done});
  final int left, total;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final low = left <= 3 && !done;
    return SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: done ? 1 : left / total,
            strokeWidth: 3.5,
            backgroundColor: fc.surfaceSunken,
            color: low ? fc.wrong : fc.text,
          ),
          MediaQuery.withNoTextScaling(
            child: Text('$left', style: FType.number(14, color: low ? fc.wrong : fc.text)),
          ),
        ],
      ),
    );
  }
}

class _Clock extends StatelessWidget {
  const _Clock({required this.seconds, required this.color});
  final int seconds;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = seconds.clamp(0, 999);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_rounded, color: color, size: 20),
        const SizedBox(width: 4),
        MediaQuery.withNoTextScaling(
          child: Text(
            '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
            style: FType.number(16, color: color),
          ),
        ),
      ],
    );
  }
}

/// You vs the labelled bot.
class _VersusBar extends StatelessWidget {
  const _VersusBar({
    required this.you,
    required this.bot,
    required this.botName,
    required this.botLevel,
    required this.accent,
    this.status,
    this.answered = false,
    this.emoji,
  });

  final int you, bot, botLevel;
  final String botName;
  final Color accent;

  /// «Bot is thinking…» / «Bot answered» (null = nothing to say).
  final String? status;
  final bool answered;

  /// The bot's emoji reaction to the last answer (null = none).
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StudentAvatar(size: 28, color: accent),
              const SizedBox(width: 6),
              Flexible(child: Text(g.you, maxLines: 1, overflow: TextOverflow.ellipsis, style: FType.label.copyWith(color: fc.text))),
              const SizedBox(width: 6),
              Text('$you', style: FType.number(18, color: fc.text)),
              const Spacer(),
              Text('$bot', style: FType.number(18, color: fc.text)),
              const SizedBox(width: 6),
              _BotReaction(emoji: emoji, child: FhemtRobot(size: 28, level: botLevel)),
            ],
          ),
          // the full label, never cut: it is a bot
          Align(alignment: AlignmentDirectional.centerEnd, child: BotLabel(text: botName)),
          if (status != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (answered) Icon(Icons.check_circle_rounded, size: 14, color: fc.bot),
                  if (answered) const SizedBox(width: 4),
                  Text(
                    status!,
                    style: FType.caption.copyWith(color: answered ? fc.text : fc.textSoft),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The bot's fixed emoji reaction, next to its robot (a bot reaction:
/// it sits on the labelled robot). Pops in unless reduce motion is on.
class _BotReaction extends StatelessWidget {
  const _BotReaction({required this.emoji, required this.child});
  final String? emoji;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = FhemtLook.of(context);
    final e = emoji;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (e != null)
          PositionedDirectional(
            top: -14,
            start: -16,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(e),
              tween: Tween(begin: look.animate ? 0.4 : 1, end: 1),
              duration: look.d(FMotion.normal),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Transform.scale(scale: v, child: child),
              child: Text(e, style: const TextStyle(fontSize: 20)),
            ),
          ),
      ],
    );
  }
}

class _BotBubble extends StatelessWidget {
  const _BotBubble({required this.text, required this.level});
  final String text;
  final int level;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FhemtRobot(size: 32, level: level),
          const SizedBox(width: KSpace.sm),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
              decoration: BoxDecoration(
                color: fc.tint(fc.bot, 0.14),
                borderRadius: BorderRadius.circular(KRadius.card),
              ),
              child: Text(text, style: FType.body.copyWith(color: fc.text)),
            ),
          ),
        ],
      ),
    );
  }
}

/// True/false: the proposed answer. Find the mistake: the WRONG proposed
/// answer, struck through, and what to do.
class _Claim extends StatelessWidget {
  const _Claim({required this.item, required this.accent});
  final GameItem item;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final fix = item.kind == ItemKind.fixMistake;
    final c = fix ? fc.wrong : accent;
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.tint(c, 0.12),
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(g.proposed, style: FType.label.copyWith(color: fc.textSoft)),
          const SizedBox(height: 4),
          Directionality(
            textDirection: contentDirection(item.prompt),
            child: MathText(
              item.claim ?? '',
              shrinkMath: true,
              style: FType.bodyStrong.copyWith(
                color: fc.text,
                decoration: fix ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(fix ? g.fixIt : g.isItRight, style: FType.label.copyWith(color: fc.readable(c))),
        ],
      ),
    );
  }
}

enum _Opt { open, right, wrong, dim }

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.label,
    required this.state,
    required this.onTap,
    this.letter,
    this.icon,
    this.bot = false,
  });

  final String label;
  final String? letter;
  final IconData? icon;
  final _Opt state;
  final VoidCallback onTap;

  /// The labelled bot picked this option (shown with the solution).
  final bool bot;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final c = switch (state) {
      _Opt.right => fc.success,
      _Opt.wrong => fc.wrong,
      _ => fc.hairline,
    };
    return WrongShake(
      active: state == _Opt.wrong,
      child: AnimatedOpacity(
      duration: look.d(FMotion.fast),
      opacity: state == _Opt.dim ? 0.5 : 1,
      child: Material(
        color: state == _Opt.right
            ? fc.tint(fc.success, 0.18)
            : state == _Opt.wrong
            ? fc.tint(fc.wrong, 0.16)
            : fc.surface,
        borderRadius: BorderRadius.circular(KRadius.button),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.button),
          onTap: state == _Opt.open ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KRadius.button),
              border: Border.all(color: c, width: state == _Opt.open ? 1 : 2),
            ),
            child: Row(
              children: [
                if (letter != null)
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: fc.surfaceSunken, borderRadius: BorderRadius.circular(8)),
                    child: Text(letter!, style: FType.label.copyWith(color: fc.textSoft)),
                  )
                else if (icon != null)
                  Icon(icon, color: fc.textSoft),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  child: MathText(label, shrinkMath: true, style: FType.bodyStrong.copyWith(color: fc.text)),
                ),
                if (bot)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Tooltip(
                      message: GamesStrings.of(context).botsPick,
                      child: const FhemtRobot(size: 22),
                    ),
                  ),
                if (state == _Opt.right) Icon(Icons.check_circle_rounded, color: fc.success),
                if (state == _Opt.wrong) Icon(Icons.cancel_rounded, color: fc.wrong),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.right, required this.timeUp, required this.solution, this.rightAnswer});

  final bool right, timeUp;
  final String solution;
  final String? rightAnswer;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final c = right ? fc.success : fc.warning;
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(color: fc.tint(c, 0.12), borderRadius: BorderRadius.circular(KRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(right ? Icons.check_circle_rounded : Icons.lightbulb_rounded, color: c),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  timeUp ? g.timeUp : (right ? g.right : g.notThis),
                  style: FType.headline.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
          if (!right && rightAnswer != null) ...[
            const SizedBox(height: 4),
            Directionality(
              textDirection: contentDirection(rightAnswer!),
              child: MathText(g.rightAnswer(rightAnswer!), shrinkMath: true, style: FType.bodyStrong.copyWith(color: fc.text)),
            ),
          ],
          if (solution.trim().isNotEmpty) ...[
            const SizedBox(height: KSpace.sm),
            Directionality(
              textDirection: contentDirection(solution),
              child: MathText(solution, shrinkMath: true, style: FType.body.copyWith(color: fc.text)),
            ),
          ],
        ],
      ),
    );
  }
}
