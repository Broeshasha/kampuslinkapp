import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../ui/fhemt/haptics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/assess/assess_models.dart';
import '../../data/assess/assess_providers.dart';
import '../../data/assess/v2_assess.dart' show isLocalAssessId;
import '../../l10n/app_localizations.dart';
import '../../ui/max_width.dart';
import '../../ui/states.dart';
import 'assess_widgets.dart';
import 'exam_pages.dart' show ExamPage, examRemaining;

/// Mock exam, "question by question": one question per screen, each one
/// timed by its official points (harder questions are worth more, so they
/// get more time). Time saved on a question carries over to the next ones.
/// When a question's time runs out the paper moves on by itself. The whole
/// paper still ends at its real duration. Students answer on paper, then
/// correct themselves in the normal correction screen (ExamPage).
///
/// The step state lives on the phone only (prefs), the attempt itself is
/// the normal one (synced as before).
class ExamStep {
  const ExamStep(this.exerciseIndex, this.exercise, this.part);

  final int exerciseIndex;
  final ExamExercise exercise;
  final ExamPart? part;

  double get points => part?.points ?? exercise.points;
  String get key => scoreKey(exercise.id, part?.id ?? '-');
}

List<ExamStep> examSteps(ExamPaper paper) => [
  for (var e = 0; e < paper.exercises.length; e++)
    if (paper.exercises[e].parts.isEmpty)
      ExamStep(e, paper.exercises[e], null)
    else
      for (final p in paper.exercises[e].parts) ExamStep(e, paper.exercises[e], p),
];

/// Seconds a step is worth: its share of the paper's points.
int stepBudgetSeconds(ExamStep s, ExamPaper paper) {
  final total = paper.totalPoints <= 0 ? 1.0 : paper.totalPoints;
  final secs = s.points / total * paper.durationMin * 60;
  return secs.round().clamp(60, paper.durationMin * 60);
}

const _modeKey = 'exam_mode:';
const _stateKey = 'exam_step:';

/// "step" when the attempt was started question by question.
bool isStepAttempt(WidgetRef ref, String attemptId) =>
    ref.read(sharedPrefsProvider).getString('$_modeKey$attemptId') == 'step';

Future<void> markStepAttempt(WidgetRef ref, String attemptId) =>
    ref.read(sharedPrefsProvider).setString('$_modeKey$attemptId', 'step');

class _StepState {
  _StepState({
    this.index = 0,
    DateTime? qStart,
    this.bank = 0,
    Set<String>? skipped,
    Set<String>? late,
  }) : qStart = qStart ?? DateTime.now(),
       skipped = skipped ?? {},
       late = late ?? {};

  int index;
  DateTime qStart;
  int bank; // seconds saved so far
  final Set<String> skipped;
  final Set<String> late;

  Map<String, Object> toJson() => {
    'i': index,
    'q': qStart.toUtc().toIso8601String(),
    'b': bank,
    's': skipped.toList(),
    'l': late.toList(),
  };

  static _StepState? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return _StepState(
        index: (m['i'] as num).toInt(),
        qStart: DateTime.parse('${m['q']}').toLocal(),
        bank: (m['b'] as num).toInt(),
        skipped: {for (final s in m['s'] as List) '$s'},
        late: {for (final s in m['l'] as List) '$s'},
      );
    } catch (_) {
      return null;
    }
  }
}

class ExamStepPage extends ConsumerStatefulWidget {
  const ExamStepPage({super.key, required this.paperId, required this.attemptId});

  final int paperId;
  final String attemptId;

  @override
  ConsumerState<ExamStepPage> createState() => _ExamStepPageState();
}

class _ExamStepPageState extends ConsumerState<ExamStepPage> {
  ExamAttempt? _attempt;
  _StepState? _s;
  Timer? _timer;
  bool _done = false;
  bool _busy = false;
  final Set<int> _openedStatements = {};

  @override
  void initState() {
    super.initState();
    Analytics.screen('exam_step');
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ref.read(assessStoreProvider).attempts(widget.paperId);
    if (!mounted) return;
    ExamAttempt? a;
    for (final x in list) {
      if (x.attemptId == widget.attemptId) a = x;
    }
    final prefs = ref.read(sharedPrefsProvider);
    setState(() {
      _attempt = a;
      _s = _StepState.fromJson(prefs.getString('$_stateKey${widget.attemptId}')) ??
          _StepState(qStart: a?.startedAt);
      _done = a != null && a.status != AttemptStatus.inProgress;
    });
  }

  ExamPaper? _paper() {
    final raw = ref.read(examPaperProvider(widget.paperId)).value;
    return raw == null ? null : ExamPaper.fromMap(raw, assessItemLang(context, raw));
  }

  Future<void> _persist() async {
    final s = _s;
    if (s == null) return;
    await ref
        .read(sharedPrefsProvider)
        .setString('$_stateKey${widget.attemptId}', jsonEncode(s.toJson()));
  }

  int _allowed(ExamStep step, ExamPaper paper) =>
      stepBudgetSeconds(step, paper) + (_s?.bank ?? 0);

  int _used() => DateTime.now().difference(_s!.qStart).inSeconds;

  void _tick() {
    if (!mounted || _done || _busy) return;
    final a = _attempt;
    final paper = _paper();
    final s = _s;
    if (a == null || paper == null || s == null) return;
    if (examRemaining(a, paper.durationMin, DateTime.now()) == Duration.zero) {
      _finish();
      return;
    }
    final steps = examSteps(paper);
    if (s.index >= steps.length) {
      _finish();
      return;
    }
    if (_used() >= _allowed(steps[s.index], paper)) {
      Haptics.heavy();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).examQuestionTimeUp)),
      );
      _advance(paper, steps, late: true);
      return;
    }
    setState(() {});
  }

  Future<void> _advance(
    ExamPaper paper,
    List<ExamStep> steps, {
    bool late = false,
    bool skip = false,
  }) async {
    final s = _s!;
    final step = steps[s.index];
    final left = _allowed(step, paper) - _used();
    if (late) s.late.add(step.key);
    if (skip) s.skipped.add(step.key);
    s
      ..bank = late ? 0 : (left > 0 ? left : 0)
      ..index = s.index + 1
      ..qStart = DateTime.now();
    await _persist();
    if (s.index >= steps.length) {
      await _finish();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _finish() async {
    final a = _attempt;
    if (a == null || _busy) return;
    _busy = true;
    if (a.status == AttemptStatus.inProgress) {
      final now = DateTime.now();
      final done = a.copyWith(status: AttemptStatus.finished, finishedAt: now, at: now);
      await guard(() => ref.read(assessStoreProvider).saveAttempt(done));
      _attempt = done;
      if (mounted) ref.invalidate(examAttemptsProvider(widget.paperId));
    }
    _busy = false;
    if (mounted) setState(() => _done = true);
  }

  Future<void> _quit() async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l10n.examQuitTitle),
        content: Text(l10n.examQuitBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(l10n.examKeepGoing)),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: Text(l10n.examQuit)),
        ],
      ),
    );
    if (ok != true) return;
    final a = _attempt;
    if (a != null) {
      final saved = a.copyWith(status: AttemptStatus.abandoned, at: DateTime.now());
      Analytics.log('exam_quit', {'mode': 'step', 'question': (_s?.index ?? 0) + 1});
      await guard(() => container.read(assessStoreProvider).saveAttempt(saved));
      container.invalidate(examAttemptsProvider(widget.paperId));
    }
    navigator.pop();
  }

  void _correct() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ExamPage(paperId: widget.paperId, attemptId: widget.attemptId),
      ),
    );
  }

  static String _clock(int secs) {
    final s = secs < 0 ? 0 : secs;
    final h = s ~/ 3600;
    final m = (s % 3600 ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$r' : '$m:$r';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final raw = ref.watch(examPaperProvider(widget.paperId)).value;
    final a = _attempt;
    final s = _s;
    if (raw == null || a == null || s == null) {
      return Scaffold(appBar: AppBar(), body: const LoadingView());
    }
    final lang = assessItemLang(context, raw);
    final own = assessItemDirection(context, raw) == null ? null : lang;
    final paper = ExamPaper.fromMap(raw, lang);
    final steps = examSteps(paper);
    if (_done || s.index >= steps.length) return _summary(context, steps);

    final step = steps[s.index];
    final allowed = _allowed(step, paper);
    final left = allowed - _used();
    final total = examRemaining(a, paper.durationMin, DateTime.now()).inSeconds;
    final urgent = left <= 60;
    final firstOfExercise = s.index == 0 || steps[s.index - 1].exerciseIndex != step.exerciseIndex;
    final ex = step.exercise;
    final last = s.index == steps.length - 1;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _quit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.examQuit,
            icon: const Icon(Icons.close_rounded),
            onPressed: _quit,
          ),
          // Small phone + big text: the clock gets a bit smaller, never cut.
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.timer_outlined, color: urgent ? context.fc.wrong : kc.textPrimary),
                const SizedBox(width: KSpace.xs),
                Text(
                  _clock(left),
                  style: TextStyle(
                    color: urgent ? context.fc.wrong : kc.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: KSpace.md),
                child: Text(
                  l10n.examTotalLeft(_clock(total)),
                  style: TextStyle(color: kc.textSecondary, fontSize: 12),
                ),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(4),
            child: LinearProgressIndicator(
              value: allowed <= 0 ? 0 : (left / allowed).clamp(0.0, 1.0),
              minHeight: 4,
              color: urgent ? context.fc.wrong : kc.accent,
              backgroundColor: kc.border,
            ),
          ),
        ),
        body: AssessContentLang(lang: own, child: ListView(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, KSpace.xxl),
          children: [
            MaxWidth(
              child: Text(
                '${ex.title.isEmpty ? l10n.exerciseNumber(step.exerciseIndex + 1) : ex.title}'
                '  ·  ${l10n.examQuestionOf(s.index + 1, steps.length)}'
                '  ·  ${l10n.examPoints(formatPoints(step.points))}',
                style: TextStyle(color: kc.textSecondary, fontWeight: FontWeight.w700),
              ),
            ),
            if (s.bank > 0)
              MaxWidth(
                child: Padding(
                  padding: const EdgeInsets.only(top: KSpace.xs),
                  child: Text(
                    l10n.examTimeSaved(_clock(s.bank)),
                    style: TextStyle(color: kc.success, fontSize: 12),
                  ),
                ),
              ),
            if (ex.statement.trim().isNotEmpty || ex.figure != null || ex.table != null || ex.moreFigures.isNotEmpty)
              MaxWidth(
                child: Card(
                  margin: const EdgeInsets.only(top: KSpace.md),
                  child: ExpansionTile(
                    key: ValueKey('ex-${step.exerciseIndex}-${_openedStatements.contains(step.exerciseIndex) || firstOfExercise}'),
                    initiallyExpanded: firstOfExercise || _openedStatements.contains(step.exerciseIndex),
                    onExpansionChanged: (open) => open
                        ? _openedStatements.add(step.exerciseIndex)
                        : _openedStatements.remove(step.exerciseIndex),
                    title: Text(l10n.examExerciseText, style: const TextStyle(fontWeight: FontWeight.w700)),
                    childrenPadding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.md),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AssessText(ex.statement),
                      AssessMedia(figure: ex.figure, table: ex.table),
                      for (final f in ex.moreFigures) AssessMedia(figure: f),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: KSpace.md),
            MaxWidth(
              child: AssessBox(
                color: kc.accent,
                child: step.part == null
                    ? AssessText(ex.statement, bold: true)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (step.part!.tag.isNotEmpty) ...[
                            Text(
                              step.part!.tag,
                              style: TextStyle(color: kc.accentText, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: KSpace.sm),
                          ],
                          Expanded(child: AssessText(step.part!.prompt, bold: true)),
                        ],
                      ),
              ),
            ),
            if (step.part?.promptFigure != null)
              MaxWidth(child: AssessMedia(figure: step.part!.promptFigure)),
            const SizedBox(height: KSpace.sm),
            MaxWidth(
              child: Text(l10n.examOnPaper, style: TextStyle(color: kc.textSecondary, fontSize: 12)),
            ),
          ],
        )),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: Row(
              children: [
                // Flexible: on a small phone with big text a label wraps
                // instead of pushing the buttons off the screen.
                Flexible(
                  child: TextButton(
                    onPressed: () => _advance(paper, steps, skip: true),
                    child: Text(l10n.examSkip, textAlign: TextAlign.center),
                  ),
                ),
                const Spacer(),
                Flexible(
                  flex: 3,
                  child: FilledButton.icon(
                    onPressed: () => _advance(paper, steps),
                    icon: Icon(last ? Icons.flag_rounded : Icons.arrow_forward_rounded),
                    label: Text(last ? l10n.examFinish : l10n.examNext, textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _summary(BuildContext context, List<ExamStep> steps) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final s = _s!;
    final late = s.late.length;
    final skipped = s.skipped.length;
    final answered = (steps.length - late - skipped).clamp(0, steps.length);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.examSummaryTitle)),
      body: ListView(
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          MaxWidth(
            child: AssessBox(
              color: kc.success,
              child: Text(
                l10n.examSummaryLine(answered, skipped, late),
                style: TextStyle(color: kc.success, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (isLocalAssessId(widget.paperId)) const MaxWidth(child: PhoneOnlyNote()),
          const SizedBox(height: KSpace.md),
          for (var i = 0; i < steps.length; i++)
            MaxWidth(
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.late.contains(steps[i].key)
                      ? Icons.timer_off_outlined
                      : s.skipped.contains(steps[i].key)
                      ? Icons.skip_next_rounded
                      : Icons.check_circle_outline,
                  color: s.late.contains(steps[i].key)
                      ? context.fc.wrong
                      : s.skipped.contains(steps[i].key)
                      ? kc.textSecondary
                      : kc.success,
                ),
                title: Text(
                  '${l10n.exerciseNumber(steps[i].exerciseIndex + 1)}'
                  '${steps[i].part == null ? '' : '  ${steps[i].part!.name})'}',
                ),
                trailing: Text(l10n.examPoints(formatPoints(steps[i].points))),
              ),
            ),
          const SizedBox(height: KSpace.lg),
          MaxWidth(
            child: FilledButton.icon(
              onPressed: _correct,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(l10n.examCorrectNow),
            ),
          ),
        ],
      ),
    );
  }
}
