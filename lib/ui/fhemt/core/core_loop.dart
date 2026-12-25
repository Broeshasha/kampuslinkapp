import 'package:kampuslink/ui/fhemt/motion.dart' show WrongShake;
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../data/games/game_bot.dart' show botMomentFor;
import '../../../data/learning/option_order.dart' show keepsNaturalOrder;
import '../../../render/math_text.dart';
import '../../confetti.dart';
import '../fhemt_strings.dart';
import '../games_strings.dart';
import '../look.dart';
import '../report_button.dart';
import '../sounds.dart';
import '../skeleton.dart';
import '../streak.dart';
import '../tokens.dart';
import '../haptics.dart';
import '../celebrate.dart' show CountUp, WinMoment;

/// One question of the first match or the Daily 5 (real bac questions from
/// the reviewed banks).
class GameQuestion {
  const GameQuestion({
    required this.question,
    required this.options,
    required this.correct,
    this.solution = '',
    this.lessonTitle,
    this.year,
    this.subject = FSubject.general,
    this.questionId,
    this.optionOrder,
    this.lessonId,
    this.poolId,
  });

  final String question;

  /// The pool id of the item ("q:5302", "c:3733", "s:689:s2"): what
  /// «Report a mistake» names when there is no [questionId].
  final String? poolId;

  /// Source question id (quiz items only) and the shown -> source option
  /// order: the app sends a normal "answer" op with the source's index.
  final int? questionId;
  final List<int>? optionOrder;
  final int? lessonId;
  final List<String> options;
  final int correct;
  final String solution;

  /// The exact lesson to review after a wrong answer.
  final String? lessonTitle;
  final int? year;
  final FSubject subject;
}

/// One day of «تحدي اليوم» from `/v1/daily5/<stream>/<day>.json` (written by
/// tools/daily5/pick_daily5.py). Text is ar + en; other UI languages show
/// the Arabic (bac content stays Arabic by default). "Bac `year`" only when
/// the file has a real bac_year.
List<GameQuestion> daily5FromJson(Map<String, dynamic> doc, String lang) {
  final out = <GameQuestion>[];
  for (final q in (doc['questions'] as List? ?? const [])) {
    if (q is! Map) continue;
    // the app language, else the question's own (French subject: 'fr')
    final t = (q[lang] ?? q['ar'] ?? q['fr'] ?? q['en']) as Map? ?? const {};
    final options = [for (final o in (t['options'] as List? ?? const [])) '$o'];
    final correct = q['correct'];
    if (options.length < 2 ||
        correct is! int ||
        correct < 0 ||
        correct >= options.length) {
      continue; // never show a broken question
    }
    final title = q['lesson_title'];
    out.add(
      GameQuestion(
        question: '${t['prompt'] ?? ''}',
        options: options,
        correct: correct,
        solution: '${t['solution'] ?? ''}',
        lessonTitle: title is Map
            ? '${title[lang] ?? title['ar'] ?? ''}'
            : null,
        year: q['bac_year'] is int ? q['bac_year'] as int : null,
        questionId: q['question_id'] is int ? q['question_id'] as int : null,
        optionOrder: _optionOrder(q['option_order'], options.length),
        lessonId: q['lesson_id'] is int ? q['lesson_id'] as int : null,
        poolId: q['id'] is String ? q['id'] as String : null,
        subject: switch (q['subject']) {
          'svt' => FSubject.svt,
          'math' || 'maths' => FSubject.maths,
          'phys' || 'physics' => FSubject.physics,
          'chem' || 'chemistry' => FSubject.chemistry,
          // SQL 99: shared subjects in the M Daily 5
          'hg' => FSubject.historyGeo,
          'philo' => FSubject.philosophy,
          'eng' => FSubject.english,
          // SQL 111: TM Daily 5
          'arabic' => FSubject.arabic,
          'french' => FSubject.french,
          _ => FSubject.general,
        },
      ),
    );
  }
  return out;
}

List<int>? _optionOrder(Object? v, int n) {
  if (v is! List || v.length != n || !v.every((x) => x is int)) return null;
  final order = [for (final x in v) x as int];
  return {...order}.length == n && order.every((x) => x >= 0 && x < n)
      ? order
      : null;
}

enum GameMode { firstMatch, daily5 }

/// Game feel: haptics + our own short sounds (lib/ui/fhemt/sounds.dart:
/// silent on a silent phone or when turned off in Settings).
abstract final class GameFeedback {
  static void right() {
    // polish 11: a medium vibration for a right answer (Settings: haptics)
    Haptics.medium();
    GameSounds.right();
  }

  static void wrong() {
    Haptics.error();
    GameSounds.wrong();
  }

  static void combo() {
    Haptics.medium();
    GameSounds.combo();
  }

  static void win() {
    Haptics.medium();
    GameSounds.win();
  }
}

/// The quiz game used by the first match (vs a LABELLED bot at the
/// student's level, never rigged: its answers are fixed before the game)
/// and by «تحدي اليوم» (solution after every question).
class QuizGameView extends StatefulWidget {
  const QuizGameView({
    super.key,
    required this.mode,
    required this.questions,
    this.botAnswers = const [],
    this.botSeconds = const [],
    this.botTalks = false,
    this.botHello,
    this.secondsPerQuestion = 30,
    this.startIndex = 0,
    this.initialAnswers = const [],
    this.showFeedbackNow = false,
    this.autoAdvance = true,
    this.onFinished,
    this.onAnswers,
    this.onAnswer,
    this.onReport,
  });

  /// «⋯ / Report a mistake» on the question shown (null = no entry).
  final ValueChanged<GameQuestion>? onReport;

  final GameMode mode;
  final List<GameQuestion> questions;

  /// The bot's right/wrong per question, decided BEFORE the game from its
  /// level (fair matching, no reaction to the student's answers).
  final List<bool> botAnswers;

  /// When the bot answers each question (seconds after it appears; empty =
  /// [botDelaysFor] from the question time). It answers ON ITS OWN,
  /// visibly («Bot answered»), never at the very start.
  final List<double> botSeconds;

  /// Bot lines + emoji reactions (p2_bot_personality): friendly, never
  /// mocking, always on the labelled bot. [botHello] = its first line.
  final bool botTalks;
  final String? botHello;
  final int secondsPerQuestion;

  /// Gallery / screenshots: start mid-game with these answers (-1 = time
  /// up) and the feedback of the last one shown.
  final int startIndex;
  final List<int> initialAnswers;
  final bool showFeedbackNow;
  final bool autoAdvance;
  final ValueChanged<int>? onFinished;

  /// At the end, before [onFinished]: the shown option picked per question
  /// (-1 = time up) and the bot's score.
  final void Function(List<int> answers, int botScore)? onAnswers;

  /// Every answer as it is given (question index, shown option; -1 = time
  /// up): «تحدي اليوم» saves it so a closed app resumes at the same place.
  final void Function(int index, int choice)? onAnswer;

  @override
  State<QuizGameView> createState() => _QuizGameViewState();
}

class _QuizGameViewState extends State<QuizGameView> {
  late int _index = widget.startIndex;
  late final List<int> _answers = [...widget.initialAnswers];
  late bool _feedback = widget.showFeedbackNow;
  late int _left = widget.secondsPerQuestion;
  Timer? _timer;
  Timer? _advance;
  Timer? _botTimer;

  /// Questions the bot has answered (it answers by itself, see _startTimer).
  late int _botDone = widget.initialAnswers.length;
  late String? _line = widget.botTalks ? widget.botHello : null;
  String? _emoji;

  bool get _match => widget.mode == GameMode.firstMatch;
  bool get _hasBot => _match && widget.botAnswers.isNotEmpty;
  GameQuestion get _q => widget.questions[_index];
  int get _score => [
    for (var i = 0; i < _answers.length; i++)
      if (_answers[i] == widget.questions[i].correct) 1,
  ].length;

  /// The bot's score on screen: only questions already revealed to the
  /// student (its score never hints at the right option).
  int get _botScore => [
    for (var i = 0; i < _answers.length && i < _botDone && i < widget.botAnswers.length; i++)
      if (widget.botAnswers[i]) 1,
  ].length;

  late final List<double> _botDelays = widget.botSeconds.length >= widget.questions.length
      ? widget.botSeconds
      : botDelaysFor(widget.questions.length, widget.secondsPerQuestion, widget.questions.length * 17 + widget.botAnswers.length);

  /// The option the bot picked on question [i] (fixed by its answers).
  int? _botPick(int i) {
    if (!_hasBot || i >= _botDone || i >= widget.botAnswers.length) return null;
    final q = widget.questions[i];
    if (widget.botAnswers[i] || q.options.length < 2) return q.correct;
    final wrong = [
      for (var k = 0; k < q.options.length; k++)
        if (k != q.correct) k,
    ];
    return wrong[(i * 7 + 1) % wrong.length];
  }
  int get _combo {
    var n = 0;
    for (var i = _answers.length - 1; i >= 0; i--) {
      if (_answers[i] != widget.questions[i].correct) break;
      n++;
    }
    return n;
  }

  @override
  void initState() {
    super.initState();
    if (!_feedback) _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _botTimer?.cancel();
    if (_hasBot && _botDone <= _index && _index < _botDelays.length) {
      final i = _index;
      _botTimer = Timer(Duration(milliseconds: (_botDelays[i] * 1000).round()), () {
        if (!mounted || _feedback || _index != i) return;
        setState(() => _botDone = i + 1);
      });
    }
    _left = widget.secondsPerQuestion;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_left <= 1) {
        _answer(-1);
      } else {
        setState(() => _left--);
      }
    });
  }

  void _answer(int i) {
    if (_feedback) return;
    _timer?.cancel();
    _botTimer?.cancel();
    final right = i == _q.correct;
    right ? GameFeedback.right() : GameFeedback.wrong();
    final g = GamesStrings.of(context);
    setState(() {
      _answers.add(i);
      _feedback = true;
      // the student was faster: the bot gives its (pre-decided) answer now
      if (_hasBot && _botDone <= _index) _botDone = _index + 1;
      final m = !_hasBot || !widget.botTalks
          ? null
          : botMomentFor(
              studentRight: right,
              botRight: _index < widget.botAnswers.length ? widget.botAnswers[_index] : null,
              streak: _combo,
              index: _index,
            );
      _emoji = m == null ? null : GamesStrings.botEmoji(m);
      _line = m == null ? null : g.botInGame(m, respectful: false);
    });
    widget.onAnswer?.call(_index, i);
    if (right && _combo >= 3) GameFeedback.combo();
    if (_match && widget.autoAdvance) {
      _advance = Timer(const Duration(milliseconds: 1100), _next);
    }
  }

  void _next() {
    if (!mounted) return;
    if (_index + 1 >= widget.questions.length) {
      widget.onAnswers?.call(List.unmodifiable(_answers), _botScore);
      widget.onFinished?.call(_score);
      return;
    }
    setState(() {
      _index++;
      _feedback = false;
      _line = null;
      _emoji = null;
    });
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _advance?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final a = _q.subject == FSubject.general ? fc.brand : fc.subject(_q.subject);
    final top = MediaQuery.paddingOf(context).top;
    final picked = _feedback && _answers.length > _index
        ? _answers[_index]
        : null;
    final right = picked == _q.correct;
    return AccentWash(
      accent: a,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top + KSpace.xs),
          // Top: close, progress, timer.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
            child: Row(
              children: [
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () {},
                  icon: const Icon(Icons.close_rounded),
                ),
                Expanded(
                  child: Row(
                    children: [
                      for (var i = 0; i < widget.questions.length; i++)
                        Expanded(
                          child: Container(
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: i < _answers.length
                                  ? (_answers[i] == widget.questions[i].correct
                                        ? fc.success
                                        : fc.wrong)
                                  : i == _index
                                  ? fc.text
                                  : fc.surfaceSunken,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.sm),
                _TimerRing(
                  left: _left,
                  total: widget.secondsPerQuestion,
                  done: _feedback,
                ),
                const SizedBox(width: KSpace.sm),
              ],
            ),
          ),
          if (_match)
            _ScoreBar(
              you: _score,
              bot: _botScore,
              total: widget.questions.length,
            ),
          if (_hasBot)
            _BotStatus(
              answered: !_feedback && _botDone > _index,
              thinking: !_feedback && _botDone <= _index,
              emoji: _emoji,
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                KSpace.lg,
                KSpace.md,
                KSpace.lg,
                KSpace.lg,
              ),
              children: [
                if (_hasBot && _line != null) _BotSays(text: _line!),
                AnimatedSwitcher(
                  duration: look.d(FMotion.normal),
                  child: _combo >= 3 && _feedback && right
                      ? Center(
                          key: ValueKey(_combo),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: KSpace.sm),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: fc.tint(fc.xp, 0.3),
                              borderRadius: BorderRadius.circular(FRadius.pill),
                            ),
                            child: Text(
                              s.combo(_combo),
                              style: FType.label.copyWith(
                                color: fc.readable(fc.xp),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Row(
                  children: [
                    Text(
                      '${_index + 1}/${widget.questions.length}',
                      style: FType.number(13, color: fc.textSoft),
                    ),
                    const Spacer(),
                    if (_q.year != null)
                      Text(
                        s.bacYear(_q.year!),
                        style: FType.caption.copyWith(color: fc.textSoft),
                      ),
                    if (widget.onReport != null)
                      ReportMistakeButton(
                        onReport: () => widget.onReport!(_q),
                      ),
                  ],
                ),
                const SizedBox(height: KSpace.sm),
                Directionality(
                  textDirection: contentDirection(_q.question),
                  // bac content has maths: \( \) drawn, never raw LaTeX
                  child: MathText(
                    _q.question,
                    shrinkMath: true,
                    style: FType.headline.copyWith(color: fc.text),
                  ),
                ),
                const SizedBox(height: KSpace.lg),
                for (var i = 0; i < _q.options.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: KSpace.sm),
                    child: Directionality(
                      textDirection: contentDirection(_q.question),
                      child: _Option(
                        label: _q.options[i],
                        letter: String.fromCharCode(0x41 + i),
                        state: !_feedback
                            ? _OptState.open
                            : i == _q.correct
                            ? _OptState.right
                            : i == picked
                            ? _OptState.wrong
                            : _OptState.dim,
                        bot: _feedback && _botPick(_index) == i,
                        onTap: () => _answer(i),
                      ),
                    ),
                  ),
                if (_feedback && !_match)
                  _SolutionPanel(
                    right: right,
                    timeUp: picked == -1,
                    solution: _q.solution,
                    lessonTitle: _q.lessonTitle,
                  ),
                if (_feedback && _match)
                  Center(
                    child: Text(
                      picked == -1
                          ? s.timeUp
                          : right
                          ? s.rightBang
                          : s.notThisOne,
                      style: FType.headline.copyWith(
                        color: right ? fc.success : fc.warning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_feedback && (!_match || !widget.autoAdvance))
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
                ),
                onPressed: _next,
                child: Text(
                  _index + 1 >= widget.questions.length ? s.finish : s.next,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Under the score bar in a match: «Bot is thinking…» / «Bot answered»
/// and the bot's emoji reaction (on the labelled robot).
class _BotStatus extends StatelessWidget {
  const _BotStatus({required this.answered, required this.thinking, this.emoji});
  final bool answered, thinking;
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final look = FhemtLook.of(context);
    final e = emoji;
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, 4, KSpace.lg, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (e != null)
            TweenAnimationBuilder<double>(
              key: ValueKey(e),
              tween: Tween(begin: look.animate ? 0.4 : 1, end: 1),
              duration: look.d(FMotion.normal),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Transform.scale(scale: v, child: child),
              child: Text(e, style: const TextStyle(fontSize: 20)),
            ),
          if (e != null) const SizedBox(width: 6),
          if (answered) ...[
            Icon(Icons.check_circle_rounded, size: 14, color: fc.bot),
            const SizedBox(width: 4),
          ],
          if (answered || thinking)
            Text(
              answered ? g.botAnswered : g.botThinking,
              style: FType.caption.copyWith(color: answered ? fc.text : fc.textSoft),
            ),
        ],
      ),
    );
  }
}

/// The bot's short line in a match (a bubble from the labelled bot).
class _BotSays extends StatelessWidget {
  const _BotSays({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.smart_toy_rounded, size: 28, color: fc.bot),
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

class _TimerRing extends StatelessWidget {
  const _TimerRing({
    required this.left,
    required this.total,
    required this.done,
  });
  final int left, total;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final low = left <= 5 && !done;
    return Semantics(
      label: '${FhemtStrings.of(context).timeLeft} $left',
      child: SizedBox(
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
            Text(
              '$left',
              style: FType.number(14, color: low ? fc.wrong : fc.text),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live score vs the labelled bot.
class _ScoreBar extends StatelessWidget {
  const _ScoreBar({required this.you, required this.bot, required this.total});
  final int you, bot, total;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    Widget side(String name, int n, Color c, {Widget? label}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FType.label.copyWith(color: fc.text),
                ),
              ),
              const SizedBox(width: 6),
              Text('$n', style: FType.number(16, color: fc.text)),
            ],
          ),
          ?label,
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(FRadius.pill),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: n / total),
              duration: look.d(FMotion.slow),
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 8,
                backgroundColor: fc.surfaceSunken,
                color: c,
              ),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          side(s.you, you, fc.brand),
          const SizedBox(width: KSpace.lg),
          side(
            s.botLabel,
            bot,
            fc.bot,
            label: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: BotLabel(text: s.botBeginner),
            ),
          ),
        ],
      ),
    );
  }
}

enum _OptState { open, right, wrong, dim }

class _Option extends StatelessWidget {
  const _Option({
    required this.label,
    required this.letter,
    required this.state,
    required this.onTap,
    this.bot = false,
  });

  final String label, letter;
  final _OptState state;
  final VoidCallback onTap;

  /// The labelled bot picked this option (shown after the answer).
  final bool bot;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final c = switch (state) {
      _OptState.right => fc.success,
      _OptState.wrong => fc.wrong,
      _ => fc.hairline,
    };
    return WrongShake(
      active: state == _OptState.wrong,
      child: AnimatedOpacity(
      duration: look.d(FMotion.fast),
      opacity: state == _OptState.dim ? 0.5 : 1,
      child: Material(
        color: state == _OptState.right
            ? fc.tint(fc.success, 0.18)
            : state == _OptState.wrong
            ? fc.tint(fc.wrong, 0.16)
            : fc.surface,
        borderRadius: BorderRadius.circular(KRadius.button),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.button),
          onTap: state == _OptState.open ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.sm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KRadius.button),
              border: Border.all(
                color: c,
                width: state == _OptState.open ? 1 : 2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fc.surfaceSunken,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    letter,
                    style: FType.label.copyWith(color: fc.textSoft),
                  ),
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: MathText(
                    label,
                    shrinkMath: true,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                ),
                if (bot)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Tooltip(
                      message: GamesStrings.of(context).botsPick,
                      child: Icon(Icons.smart_toy_rounded, size: 22, color: fc.bot),
                    ),
                  ),
                if (state == _OptState.right)
                  Icon(Icons.check_circle_rounded, color: fc.success),
                if (state == _OptState.wrong)
                  Icon(Icons.cancel_rounded, color: fc.wrong),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}

/// After each Daily 5 question: right -> solution + streak tick; wrong ->
/// solution + "review this lesson" (the exact lesson).
class _SolutionPanel extends StatelessWidget {
  const _SolutionPanel({
    required this.right,
    required this.timeUp,
    required this.solution,
    this.lessonTitle,
  });

  final bool right, timeUp;
  final String solution;
  final String? lessonTitle;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final c = right ? fc.success : fc.warning;
    return Container(
      margin: const EdgeInsets.only(top: KSpace.sm),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.tint(c, 0.12),
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                right ? Icons.check_circle_rounded : Icons.lightbulb_rounded,
                color: c,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  timeUp
                      ? s.timeUp
                      : right
                      ? s.rightBang
                      : s.notThisOne,
                  style: FType.headline.copyWith(color: fc.text),
                ),
              ),
              if (right)
                Text(
                  s.streakTick,
                  style: FType.label.copyWith(color: fc.readable(fc.flame)),
                ),
            ],
          ),
          const SizedBox(height: KSpace.sm),
          Text(s.solution, style: FType.label.copyWith(color: fc.textSoft)),
          Directionality(
            textDirection: contentDirection(solution),
            child: MathText(
              solution,
              shrinkMath: true,
              style: FType.body.copyWith(color: fc.text),
            ),
          ),
          if (!right && lessonTitle != null) ...[
            const SizedBox(height: KSpace.sm),
            OutlinedButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.menu_book_rounded),
              label: Text(
                '${s.reviewLesson}: $lessonTitle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ results

/// End of the first match: win with confetti, or "So close! Play again?".
class MatchResultView extends StatelessWidget {
  const MatchResultView({
    super.key,
    required this.you,
    required this.bot,
    this.onContinue,
    this.onPlayAgain,
    this.botLine,
  });

  final int you, bot;
  final VoidCallback? onContinue, onPlayAgain;

  /// The labelled bot's last word (p2_bot_personality; never mocking).
  final String? botLine;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final won = you > bot;
    return Stack(
      children: [
        AccentWash(
          accent: won ? fc.xp : fc.brand,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(KSpace.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(),
                  Icon(
                    won
                        ? Icons.emoji_events_rounded
                        : Icons.sports_score_rounded,
                    size: 96,
                    color: won ? fc.xp : fc.brandText,
                  ),
                  const SizedBox(height: KSpace.md),
                  Text(
                    won ? s.youWon : s.soClose,
                    textAlign: TextAlign.center,
                    style: FType.display.copyWith(color: fc.text),
                  ),
                  const SizedBox(height: KSpace.sm),
                  Text(
                    s.scoreLine(you, bot),
                    textAlign: TextAlign.center,
                    style: FType.number(22, color: fc.text),
                  ),
                  const SizedBox(height: KSpace.xs),
                  Center(
                    child: BotLabel(text: '${s.botLabel} · ${s.botBeginner}'),
                  ),
                  if (botLine != null) ...[
                    const SizedBox(height: KSpace.md),
                    _BotSays(text: botLine!),
                  ],
                  const Spacer(),
                  FilledButton(
                    onPressed: won ? onContinue : (onPlayAgain ?? onContinue),
                    child: Text(won ? s.continueLabel : s.playAgain),
                  ),
                  const SizedBox(height: KSpace.sm),
                  if (!won)
                    TextButton(
                      onPressed: onContinue,
                      child: Text(s.continueLabel),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (won) const Positioned.fill(child: ConfettiBurst()),
        if (won) const _PlayOnce(),
      ],
    );
  }
}

/// End of «تحدي اليوم»: flame +1, XP, progress to the next milestone,
/// optional surprise (bonus freeze or badge - never money).
class Daily5DoneView extends StatefulWidget {
  const Daily5DoneView({
    super.key,
    required this.score,
    required this.streakBefore,
    this.xp = 50,
    this.surprise = false,
    this.reminderSet = false,
    this.onHome,
    this.onReminder,
    this.onChallenge,
  });

  final int score, streakBefore, xp;
  final bool surprise, reminderSet;
  final VoidCallback? onHome, onReminder;

  /// «تحدَّ صديقًا» from the result (null = not shown).
  final VoidCallback? onChallenge;

  @override
  State<Daily5DoneView> createState() => _Daily5DoneViewState();
}

class _Daily5DoneViewState extends State<Daily5DoneView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    GameFeedback.win();
    if (FhemtLook.of(context).animate) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final now = widget.streakBefore + 1;
    final colour = flameColor(fc, bestMilestoneFor(now));
    final next = nextMilestoneFor(now);
    final prev = bestMilestoneFor(now);
    final page = AccentWash(
      accent: colour,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(KSpace.xl),
          children: [
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = Curves.elasticOut.transform(_c.value.clamp(0, 1));
                return Column(
                  children: [
                    Transform.scale(
                      scale: 0.7 + 0.3 * t,
                      child: Icon(
                        Icons.local_fire_department_rounded,
                        size: 110,
                        color: colour,
                      ),
                    ),
                    Text(
                      fNum(_c.value < 0.5 ? widget.streakBefore : now),
                      style: FType.number(56, color: fc.text),
                    ),
                  ],
                );
              },
            ),
            Text(
              s.daysInRow(now),
              textAlign: TextAlign.center,
              style: FType.title.copyWith(color: fc.text),
            ),
            const SizedBox(height: KSpace.xs),
            Text(
              '${s.todayDone} · ${s.outOf5(widget.score)}',
              textAlign: TextAlign.center,
              style: FType.small.copyWith(color: fc.textSoft),
            ),
            const SizedBox(height: KSpace.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: fc.tint(fc.xp, 0.25),
                    borderRadius: BorderRadius.circular(FRadius.pill),
                  ),
                  // polish 11: the XP counts up
                  child: CountUp(
                    value: widget.xp,
                    prefix: '+',
                    suffix: ' XP',
                    style: FType.number(15, color: fc.readable(fc.xp)),
                  ),
                ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: KSpace.lg),
              Text(
                s.daysToMilestone(next - now, next),
                style: FType.label.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.xs),
              ClipRRect(
                borderRadius: BorderRadius.circular(FRadius.pill),
                child: LinearProgressIndicator(
                  value: (now - prev) / (next - prev),
                  minHeight: 10,
                  backgroundColor: fc.surfaceSunken,
                  color: colour,
                ),
              ),
            ],
            if (widget.surprise) ...[
              const SizedBox(height: KSpace.lg),
              Container(
                padding: const EdgeInsets.all(KSpace.md),
                decoration: BoxDecoration(
                  color: fc.tint(fc.ice, 0.18),
                  borderRadius: BorderRadius.circular(KRadius.card),
                ),
                child: Row(
                  children: [
                    Icon(Icons.card_giftcard_rounded, color: fc.ice),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: Text(
                        s.surpriseFreeze,
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: KSpace.xl),
            if (!widget.reminderSet)
              FilledButton.icon(
                onPressed: widget.onReminder ?? () {},
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(s.remindTomorrow),
              ),
            const SizedBox(height: KSpace.sm),
            if (widget.onChallenge != null) ...[
              OutlinedButton.icon(
                onPressed: widget.onChallenge,
                icon: const Icon(Icons.sports_kabaddi_rounded),
                label: Text(s.challengeFriend),
              ),
              const SizedBox(height: KSpace.sm),
            ],
            OutlinedButton(
              onPressed: widget.onHome ?? () {},
              child: Text(s.backHome),
            ),
          ],
        ),
      ),
    );
    // polish 11: confetti (light in lite); the sound already played above
    return Stack(children: [page, const WinMoment(feedback: false)]);
  }
}

final _arabicLetter = RegExp(r'[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]');

/// Content direction (not the UI's): an Arabic question stays right-to-left
/// in a French or English app («الرامزة المضادة لـ ARNt» keeps its order).
TextDirection contentDirection(String text) =>
    _arabicLetter.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr;

/// The reminder slots and their times (app_config reminder_slots, SQL 81).
const reminderSlotTimes = {
  'after_school': '18:30',
  'after_dinner': '20:30',
  'late_evening': '21:30',
};

/// After the first Daily 5: "Remind you tomorrow? When do you study?".
/// Never after 22:00; the phone's permission dialog comes after a choice.
class ReminderPromptView extends StatefulWidget {
  const ReminderPromptView({
    super.key,
    this.onChoose,
    this.title,
    this.initial,
    this.times,
  });

  /// Slot -> time shown (Ramadan: the later times); null = the normal ones.
  final Map<String, String>? times;

  /// 'after_school' / 'after_dinner' / 'late_evening', or null = not now.
  final ValueChanged<String?>? onChoose;

  /// Title instead of «نذكّرك غدًا؟» (Home: "Reminder time").
  final String? title;

  /// The slot already chosen (Home: the current reminder time).
  final String? initial;

  @override
  State<ReminderPromptView> createState() => _ReminderPromptViewState();
}

class _ReminderPromptViewState extends State<ReminderPromptView> {
  late String? _slot = widget.initial;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final slots = [
      (
        'after_school',
        s.slotAfterSchool,
        widget.times?['after_school'] ?? reminderSlotTimes['after_school']!,
        Icons.backpack_outlined,
      ),
      (
        'after_dinner',
        s.slotAfterDinner,
        widget.times?['after_dinner'] ?? reminderSlotTimes['after_dinner']!,
        Icons.dinner_dining_outlined,
      ),
      (
        'late_evening',
        s.slotLate,
        widget.times?['late_evening'] ?? reminderSlotTimes['late_evening']!,
        Icons.nightlight_outlined,
      ),
    ];
    return Container(
      padding: const EdgeInsets.all(KSpace.xl),
      decoration: BoxDecoration(
        color: fc.surfaceRaised,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(KRadius.sheet),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.notifications_active_rounded, size: 40, color: fc.flame),
          const SizedBox(height: KSpace.sm),
          Text(
            widget.title ?? s.remindTomorrow,
            textAlign: TextAlign.center,
            style: FType.title.copyWith(color: fc.text),
          ),
          Text(
            s.whenStudy,
            textAlign: TextAlign.center,
            style: FType.body.copyWith(color: fc.textSoft),
          ),
          const SizedBox(height: KSpace.lg),
          for (final (id, label, time, icon) in slots)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: Material(
                color: _slot == id ? fc.tint(fc.brand, 0.25) : fc.surface,
                borderRadius: BorderRadius.circular(KRadius.button),
                child: InkWell(
                  borderRadius: BorderRadius.circular(KRadius.button),
                  onTap: () => setState(() => _slot = id),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(KRadius.button),
                      border: Border.all(
                        color: _slot == id ? fc.brand : fc.hairline,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, color: fc.text),
                        const SizedBox(width: KSpace.md),
                        Expanded(
                          child: Text(
                            label,
                            style: FType.bodyStrong.copyWith(color: fc.text),
                          ),
                        ),
                        Text(time, style: FType.number(14, color: fc.textSoft)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: KSpace.xs),
          Text(
            s.permissionNext,
            textAlign: TextAlign.center,
            style: FType.caption.copyWith(color: fc.textSoft),
          ),
          const SizedBox(height: KSpace.md),
          FilledButton(
            onPressed: _slot == null
                ? null
                : () => widget.onChoose?.call(_slot),
            child: Text(s.remindMe),
          ),
          TextButton(
            onPressed: () => widget.onChoose?.call(null),
            child: Text(s.notNow),
          ),
        ],
      ),
    );
  }
}

/// Home card for «تحدي اليوم»: ready / in progress / done / loading.
enum Daily5State { ready, inProgress, done, loading }

class Daily5Card extends StatelessWidget {
  const Daily5Card({
    super.key,
    required this.state,
    this.done = 0,
    this.offline = false,
    this.onStart,
    this.reminderTime,
    this.onReminder,
  });

  final Daily5State state;
  final int done;
  final bool offline;
  final VoidCallback? onStart;

  /// "HH:MM" of the study reminder when it is on, null = off.
  final String? reminderTime;

  /// Opens the reminder-time choice; null = no reminder action.
  final VoidCallback? onReminder;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    if (state == Daily5State.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: KSpace.lg),
        child: SkeletonShimmer(
          child: SkeletonBlock(height: 150, radius: KRadius.card),
        ),
      );
    }
    final finished = state == Daily5State.done;
    final c = finished ? fc.success : fc.flame;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KRadius.card),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [fc.tint(c, 0.45), fc.tint(c, 0.12)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, color: fc.readable(c)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  s.daily5,
                  style: FType.title.copyWith(color: fc.text),
                ),
              ),
              // Progress only: the streak lives in the Home header (6 Dec).
              if (finished)
                Icon(Icons.check_circle_rounded, color: fc.success)
              else
                Text(
                  '${fNum(done)}/5',
                  key: const ValueKey('daily5-count'),
                  style: FType.number(16, color: fc.textSoft),
                ),
            ],
          ),
          Text(
            finished ? s.daily5Done : s.daily5Line,
            style: FType.body.copyWith(color: fc.text),
          ),
          const SizedBox(height: KSpace.sm),
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: Container(
                    height: 8,
                    margin: const EdgeInsetsDirectional.only(end: 4),
                    decoration: BoxDecoration(
                      color: i < (finished ? 5 : done) ? c : fc.surfaceSunken,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: KSpace.md),
          // one row: the main button + the reminder link beside it
          // (compact: keeps «Continue» on the first screen at text 1.3)
          Row(
            children: [
              if (!finished) ...[
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: FhemtColors.mainFill(c),
                    foregroundColor: FhemtColors.onMain,
                  ),
                  onPressed: onStart ?? () {},
                  child: Text(
                    state == Daily5State.inProgress ? s.continueLabel : s.start,
                  ),
                ),
                const SizedBox(width: KSpace.sm),
              ],
              if (onReminder != null)
                Flexible(
                  child: TextButton.icon(
                    key: const ValueKey('daily5-reminder'),
                    style: TextButton.styleFrom(
                      foregroundColor: fc.text,
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
                    ),
                    onPressed: onReminder,
                    icon: Icon(
                      reminderTime == null
                          ? Icons.notifications_none_rounded
                          : Icons.notifications_active_rounded,
                      size: 20,
                    ),
                    label: Text(
                      reminderTime == null
                          ? s.setReminderTime
                          : s.reminderAt(reminderTime!),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: FType.small.copyWith(color: fc.text),
                    ),
                  ),
                )
              else if (offline && !finished)
                Flexible(
                  child: Text(
                    s.worksWithoutNet,
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ),
            ],
          ),
          if (offline && !finished && onReminder != null)
            Text(
              s.worksWithoutNet,
              style: FType.caption.copyWith(color: fc.textSoft),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ onboarding look

/// One stream in a picker.
typedef StreamChoice = ({String code, String label, String? icon, bool open, bool waiting});

/// The icon keys the server can send for a stream (SQL 233) and the colour
/// that goes with each. A key that is missing or not here = [_neutralLook].
const streamLooks = <String, (IconData, FSubject)>{
  'science': (Icons.science_rounded, FSubject.svt),
  'math': (Icons.functions_rounded, FSubject.maths),
  'tools': (Icons.precision_manufacturing_rounded, FSubject.physics),
  'trending': (Icons.trending_up_rounded, FSubject.historyGeo),
  'book': (Icons.menu_book_rounded, FSubject.philosophy),
  'languages': (Icons.translate_rounded, FSubject.english),
  'school': (Icons.school_rounded, FSubject.general),
  'palette': (Icons.palette_rounded, FSubject.french),
  'sport': (Icons.sports_soccer_rounded, FSubject.chemistry),
  'star': (Icons.star_rounded, FSubject.islamic),
  'computer': (Icons.computer_rounded, FSubject.physics),
  'globe': (Icons.public_rounded, FSubject.historyGeo),
  'music': (Icons.music_note_rounded, FSubject.arabic),
  'law': (Icons.balance_rounded, FSubject.philosophy),
};
const _neutralLook = (Icons.school_rounded, FSubject.general);

(IconData, FSubject) streamLook(String? icon) => streamLooks[icon] ?? _neutralLook;

/// A stream: open = a tap picks it; closed = "Soon" and a tap opens the
/// waiting list.
class StreamChoiceTile extends StatelessWidget {
  const StreamChoiceTile({super.key, required this.choice, this.onTap, this.selected = false});

  final StreamChoice choice;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final (icon, subject) = streamLook(choice.icon);
    final c = subject.color;
    final open = choice.open;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Material(
        key: ValueKey('stream-${choice.code}'),
        color: fc.tint(c, open ? 0.16 : 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.card),
          side: selected ? BorderSide(color: fc.brandText, width: 2) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: open ? c : fc.tint(c, 0.3),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: open ? FhemtColors.onColor(c) : fc.textSoft),
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, box) => WholeWordsText(
                          choice.label,
                          maxWidth: box.maxWidth,
                          style: FType.headline.copyWith(color: open ? fc.text : fc.textSoft),
                        ),
                      ),
                      if (!open) Text(choice.waiting ? '${s.soon} · ${s.notifyMeDone}' : s.soon, style: FType.caption.copyWith(color: fc.textSoft)),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.sm),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : open
                      ? Icons.arrow_forward_rounded
                      : choice.waiting
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: open && !selected ? fc.text : fc.brandText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Onboarding screen A: «أنا أحضّر...» one tap. No stream is written in the
/// app: [streams] is the server's list, in its order.
class StreamPickView extends StatelessWidget {
  const StreamPickView({
    super.key,
    required this.streams,
    this.onPick,
    this.onClosed,
    this.onLanguage,
    this.notLoaded,
  });

  final List<StreamChoice> streams;

  /// The server's code of an open stream.
  final ValueChanged<String>? onPick;

  /// A closed one: the waiting list.
  final VoidCallback? onClosed;

  /// 'ar' / 'fr' / 'en' from the small switch (null = look only).
  final ValueChanged<String>? onLanguage;

  /// Shown instead of the buttons while there is no list.
  final Widget? notLoaded;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final missing = streams.isEmpty ? notLoaded : null;
    return ColoredBox(
      color: fc.bg,
      child: SafeArea(
        // small phones / large text / many streams: scrolls
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(KSpace.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (box.maxHeight - 2 * KSpace.xl).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'ar', label: Text('ع')),
                        ButtonSegment(value: 'fr', label: Text('Fr')),
                        ButtonSegment(value: 'en', label: Text('En')),
                      ],
                      selected: {s.lang},
                      showSelectedIcon: false,
                      onSelectionChanged: (v) => onLanguage?.call(v.first),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: KSpace.lg),
                      Text(
                        'فهمت',
                        textAlign: TextAlign.center,
                        style: FType.display.copyWith(
                          color: fc.text,
                          fontSize: 40,
                        ),
                      ),
                      const SizedBox(height: KSpace.xl),
                      Text(
                        s.iPrepare,
                        style: FType.title.copyWith(color: fc.text),
                      ),
                      const SizedBox(height: KSpace.lg),
                      if (missing != null) SizedBox(height: 300, child: missing),
                      // University = FROZEN (founder, Dec 2026): bac only.
                      for (final c in streams)
                        StreamChoiceTile(choice: c, onTap: c.open ? () => onPick?.call(c.code) : onClosed),
                    ],
                  ),
                  const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Why a username was refused (server reasons of check_username /
/// set_bac_profile).
enum UsernameProblem { format, taken, notAllowed, failed }

/// The server's rule (set_bac_profile): 3-20 of a-z 0-9 _ .
final usernamePattern = RegExp(r'^[a-z0-9_.]{3,20}$');

/// Onboarding screen B: username with 3 suggestions + reroll. Without
/// callbacks it is the gallery look.
class UsernameView extends StatefulWidget {
  const UsernameView({
    super.key,
    required this.suggestions,
    this.onReroll,
    this.onSubmit,
  });

  final List<String> suggestions;

  /// 3 new free names from the server.
  final Future<List<String>> Function()? onReroll;

  /// Saves the name; returns null when done, else why not.
  final Future<UsernameProblem?> Function(String name)? onSubmit;

  @override
  State<UsernameView> createState() => _UsernameViewState();
}

class _UsernameViewState extends State<UsernameView> {
  late List<String> _names = widget.suggestions;
  late final _ctrl = TextEditingController(
    text: widget.suggestions.isEmpty ? '' : widget.suggestions.first,
  );
  UsernameProblem? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _reroll() async {
    final f = widget.onReroll;
    if (f == null || _busy) return;
    setState(() => _busy = true);
    try {
      final names = await f();
      if (mounted && names.isNotEmpty) {
        setState(() {
          _names = names;
          _ctrl.text = names.first;
          _problem = null;
        });
      }
    } catch (_) {
      // keep the names on screen; the student can type one
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final f = widget.onSubmit;
    if (f == null || _busy) return;
    final name = _ctrl.text.trim().toLowerCase();
    if (!usernamePattern.hasMatch(name)) {
      setState(() => _problem = UsernameProblem.format);
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    UsernameProblem? p;
    try {
      p = await f(name);
    } catch (_) {
      p = UsernameProblem.failed;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _problem = p;
      });
    }
  }

  String _problemText(FhemtStrings s) => switch (_problem!) {
    UsernameProblem.format => s.usernameFormat,
    UsernameProblem.taken => s.usernameTaken,
    UsernameProblem.notAllowed => s.usernameNotAllowed,
    UsernameProblem.failed => s.tryAgainError,
  };

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return ColoredBox(
      color: fc.bg,
      child: SafeArea(
        // small phones / large text: scrolls, the button stays at the bottom when there is room
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(KSpace.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: KSpace.xl),
                    Text(
                      s.pickUsername,
                      style: FType.title.copyWith(color: fc.text),
                    ),
                    const SizedBox(height: KSpace.lg),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: TextField(
                        controller: _ctrl,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        maxLength: 20,
                        // no autocorrect, latin keyboard
                        keyboardType: TextInputType.visiblePassword,
                        onChanged: (_) {
                          if (_problem != null) setState(() => _problem = null);
                        },
                        onSubmitted: (_) => _submit(),
                        style: FType.headline.copyWith(color: fc.text),
                        decoration: InputDecoration(
                          filled: true,
                          counterText: '',
                          fillColor: fc.surfaceSunken,
                          prefixText: '@',
                          errorText: _problem == null ? null : _problemText(s),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(KRadius.button),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(
                      s.usernameHint,
                      style: FType.small.copyWith(color: fc.textSoft),
                    ),
                    const SizedBox(height: KSpace.lg),
                    Wrap(
                      spacing: KSpace.sm,
                      runSpacing: KSpace.sm,
                      children: [
                        for (final u in _names)
                          ActionChip(
                            label: Text(
                              '@$u',
                              textDirection: TextDirection.ltr,
                            ),
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _ctrl.text = u;
                                    _problem = null;
                                  }),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.casino_outlined, size: 18),
                          label: Text(s.anotherOne),
                          onPressed: _busy ? null : _reroll,
                        ),
                      ],
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(s.start),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How a push looks on the lock screen (preview only; real texts come from
/// kl_notification_templates).
class PushPreview extends StatelessWidget {
  const PushPreview({
    super.key,
    required this.title,
    required this.body,
    this.time = '20:30',
  });

  final String title, body, time;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: 6),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surfaceRaised,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: fc.brand,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              'ف',
              style: FType.headline.copyWith(color: FPalette.white, height: 1),
            ),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Fhemt',
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                    const Spacer(),
                    Text(
                      time,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  ],
                ),
                Text(title, style: FType.bodyStrong.copyWith(color: fc.text)),
                Text(body, style: FType.small.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The bot's answers for a match: [level] 0..1 chance of a right answer,
/// fixed by [seed] before the game (never reacts to the student).
List<bool> botAnswersFor(int questions, double level, int seed) {
  final r = math.Random(seed);
  return [for (var i = 0; i < questions; i++) r.nextDouble() < level];
}

/// When the match bot answers (seconds after each question appears): 45%
/// to 75% of [seconds], different per question, fixed by [seed]. Human-
/// like, never instant.
List<double> botDelaysFor(int questions, int seconds, int seed) {
  final r = math.Random(seed);
  return [
    for (var i = 0; i < questions; i++)
      math.max(2.0, seconds * (0.45 + 0.30 * r.nextDouble())),
  ];
}

/// «Play again»: the same questions in a NEW order with NEW option orders
/// (the correct index and the shown -> source order follow). Never the
/// same order as [previous] when there are 2+ questions.
List<GameQuestion> reshuffledRound(
  List<GameQuestion> base,
  math.Random r, {
  List<GameQuestion> previous = const [],
}) {
  List<GameQuestion> once() {
    final qs = [...base]..shuffle(r);
    return [for (final q in qs) shuffledOptions(q, r)];
  }

  var out = once();
  bool same() =>
      out.length == previous.length &&
      [for (var i = 0; i < out.length; i++) out[i].question == previous[i].question].every((x) => x);
  for (var i = 0; i < 6 && out.length > 1 && same(); i++) {
    out = once();
  }
  return out;
}

/// [q] with its options in a new order; [GameQuestion.correct] and
/// [GameQuestion.optionOrder] (shown -> source) stay right.
GameQuestion shuffledOptions(GameQuestion q, math.Random r) {
  final perm = List<int>.generate(q.options.length, (i) => i)..shuffle(r);
  if (keepsNaturalOrder(q.options)) perm.sort();
  final old = q.optionOrder;
  return GameQuestion(
    question: q.question,
    options: [for (final k in perm) q.options[k]],
    correct: perm.indexOf(q.correct),
    solution: q.solution,
    lessonTitle: q.lessonTitle,
    year: q.year,
    subject: q.subject,
    questionId: q.questionId,
    // unknown source order stays unknown (no answer op is sent for it)
    optionOrder: old == null ? null : [for (final k in perm) old[k]],
    lessonId: q.lessonId,
    poolId: q.poolId,
  );
}

/// Plays the win sound once when shown.
class _PlayOnce extends StatefulWidget {
  const _PlayOnce();

  @override
  State<_PlayOnce> createState() => _PlayOnceState();
}

class _PlayOnceState extends State<_PlayOnce> {
  @override
  void initState() {
    super.initState();
    GameFeedback.win();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Wraps between words only: when the longest word does not fit the width
/// (small phone, large text), the text gets a little smaller instead of
/// breaking the word ("expérimentale / s").
class WholeWordsText extends StatelessWidget {
  const WholeWordsText(
    this.text, {
    super.key,
    required this.style,
    required this.maxWidth,
  });

  final String text;
  final TextStyle style;

  /// The width the text gets (known by the caller: works inside scrolling
  /// and intrinsic layouts, where measuring is not allowed).
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    // the same font the Text below gets (theme font + this style)
    final full = DefaultTextStyle.of(context).style.merge(style);
    var widest = 0.0;
    for (final w in text.split(RegExp(r'\s+'))) {
      final p = TextPainter(
        text: TextSpan(text: w, style: full),
        textDirection: dir,
        textScaler: scaler,
      )..layout();
      if (p.width > widest) widest = p.width;
      p.dispose();
    }
    final size = full.fontSize ?? 16;
    final fit = widest > maxWidth && maxWidth > 0
        ? (size * maxWidth / widest * 0.98).clamp(size * 0.6, size)
        : size;
    return Text(text, style: style.copyWith(fontSize: fit.toDouble()));
  }
}

/// One stream of the "Other streams" sheet.
typedef OtherStream = ({int id, String label});

/// "Not open yet": the streams the server has not opened. Honest: their bac
/// papers differ from ours, so they are not open; "Notify me" joins the waitlist.
class OtherStreamsSheet extends StatefulWidget {
  const OtherStreamsSheet({
    super.key,
    required this.streams,
    this.onNotify,
    this.waiting = const {},
  });

  final List<OtherStream> streams;

  /// true = saved. Null = look only.
  final Future<bool> Function(OtherStream stream)? onNotify;

  /// The streams this student already asked about.
  final Set<int> waiting;

  @override
  State<OtherStreamsSheet> createState() => _OtherStreamsSheetState();
}

class _OtherStreamsSheetState extends State<OtherStreamsSheet> {
  late final Set<int> _waiting = {...widget.waiting};
  int? _busy;
  bool _failed = false;

  Future<void> _notify(OtherStream st) async {
    final f = widget.onNotify;
    if (f == null) return;
    setState(() {
      _busy = st.id;
      _failed = false;
    });
    final ok = await f(st);
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (ok) _waiting.add(st.id);
      _failed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Material(
      color: fc.surface,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(KRadius.sheet),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.otherStreamsTitle,
                style: FType.title.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.sm),
              Text(
                s.otherStreamsLine,
                style: FType.body.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.lg),
              for (final st in widget.streams)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          st.label,
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                      ),
                      const SizedBox(width: KSpace.sm),
                      if (_waiting.contains(st.id))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notifications_active_rounded,
                              size: 18,
                              color: fc.brandText,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              s.notifyMeDone,
                              style: FType.label.copyWith(color: fc.brandText),
                            ),
                          ],
                        )
                      else
                        OutlinedButton(
                          onPressed: _busy != null || widget.onNotify == null
                              ? null
                              : () => _notify(st),
                          child: _busy == st.id
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(s.notifyMe),
                        ),
                    ],
                  ),
                ),
              if (_failed)
                Text(
                  s.tryAgainError,
                  style: FType.small.copyWith(color: fc.danger),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
