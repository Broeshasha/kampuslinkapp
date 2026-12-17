import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/plan_core.dart';
import '../../brain/planner.dart' show extraAllowed, extraBlocks;
import '../../brain/recap_notes.dart' show pickNote;
import '../../brain/skill_levels.dart' show SkillLevelName;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/brain/brain_service.dart' show BrainSource;
import '../../data/learning/learning_providers.dart' show quizRepositoryProvider;
import '../../data/learning/quiz_repository.dart' show QuizQuestion;
import '../../data/lessons/lesson_content.dart' show pickLanguage;
import '../../data/providers.dart' show appDatabaseProvider, outboxRepositoryProvider, progressRepositoryProvider;
import '../../ui/celebration_burst.dart';
import '../../ui/fhemt/tokens.dart';
import '../home/flash_card.dart';
import '../home/quick_question_card.dart';
import 'brain_strings.dart';

/// What one brain session shows now.
enum _Show { loading, item, done, nothing }

/// A brain session (BRAIN_V1_SPEC 9 + 10.4): the picker over the existing
/// question card (QuickQuestionCard) and flashcard (FlashCardView). Ends at
/// the finish line with "Done for today" (one small burst, nothing plays by
/// itself after it); "A bit more" adds 5 minutes, at most 2 a day.
/// Struggle ladder: easier item -> hint -> worked example -> (video: hidden)
/// -> the skill rests today with a kind line. A wrong option that matches a
/// known misconception shows its text and fix.
class BrainSessionPage extends ConsumerStatefulWidget {
  const BrainSessionPage({super.key, required this.moduleId, this.extra = false, this.runOverride});

  final int moduleId;

  /// Start with "a bit more" (5 minutes, mixed) instead of today's plan.
  final bool extra;

  /// Tests: a ready context (no database).
  final Future<BrainRun?> Function()? runOverride;

  @override
  ConsumerState<BrainSessionPage> createState() => _BrainSessionPageState();
}

class _BrainSessionPageState extends ConsumerState<BrainSessionPage> {
  _Show _show = _Show.loading;
  BrainRun? _run;
  PlanSession? _ses;
  Pick? _pick;
  QuizQuestion? _q;
  ({String front, String back})? _card;
  String? _text;
  ({String problem, List<String> steps, String? answer})? _example;
  bool? _correct;
  int? _chosen;
  Explanation? _explain;
  String? _restNote;
  String? _note;
  bool _short = false;
  bool _extraMode = false;
  bool _finished = false;
  double _doneS = 0;
  final _clock = Stopwatch();
  final List<Pick> _allPicks = [];
  late final BrainPlanService _svc = ref.read(brainPlanServiceProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    // left before the finish line: a quit (spec 10.3), no reproach anywhere
    final ses = _ses, run = _run;
    if (!_finished && ses != null && run != null && ses.elapsed > 0) {
      run.state.recordSession(_svc.today, _doneS + ses.elapsed, quit: !_extraMode, short: _short);
      unawaited(_svc.saveRun(run));
      unawaited(_svc.savePicks([..._allPicks]));
    }
    super.dispose();
  }

  Future<void> _load() async {
    final run = await (widget.runOverride ?? () => _svc.run(widget.moduleId))();
    if (!mounted) return;
    if (run == null) {
      setState(() => _show = _Show.nothing);
      return;
    }
    _run = run;
    if (widget.extra) {
      _startExtra(count: false);
    } else {
      final cached = await _svc.cachedPlan();
      final plan = cached != null && cached.moduleId == widget.moduleId ? cached.plan : null;
      if (plan == null) {
        _startExtra(count: false);
      } else {
        _short = plan.short;
        _ses = PlanSession(run.ctx, plan.blocks, plan.finishS);
      }
    }
    await _advance();
  }

  void _startExtra({bool count = true}) {
    final run = _run!;
    if (count) {
      _doneS += _ses?.elapsed ?? 0;
      _allPicks.addAll(_ses?.picks ?? const []);
      run.state.addExtra(_svc.today);
    }
    _extraMode = true;
    final (blocks, s) = extraBlocks();
    _ses = PlanSession(run.ctx, blocks, s, mode: 'extra');
  }

  String get _lang => BrainStrings.of(context).lang;

  Future<void> _advance() async {
    final ses = _ses!, run = _run!;
    _q = null;
    _card = null;
    _text = null;
    _example = null;
    _correct = null;
    _chosen = null;
    _explain = null;
    while (true) {
      final pk = ses.next();
      if (pk == null) return _finish();
      _pick = pk;
      final id = itemNumber(pk.item);
      switch (pk.kind) {
        case 'question':
          final found = id == null ? null : await ref.read(quizRepositoryProvider).questionById(id, _lang);
          if (found == null) {
            ses.used.add(pk.item); // not on this phone: never again in this session
            continue;
          }
          _q = found.question;
        case 'card':
          final c = id == null ? null : await _cardText(id);
          if (c == null) {
            ses.used.add(pk.item);
            continue;
          }
          _card = c;
        case 'key_idea':
          _text = run.ladder.keyIdea(pk.skill, _lang);
          if (_text == null) continue; // not published: the learn block goes on
        case 'worked_example':
          _example = run.ladder.workedExample(pk.skill, _lang);
          if (_example == null) {
            ses.skipView(pk); // not published: the next rung (rest)
            _noteRest();
            continue;
          }
        default: // video: hidden until videos exist
          ses.skipView(pk);
          _noteRest();
          continue;
      }
      break;
    }
    _clock
      ..reset()
      ..start();
    if (mounted) setState(() => _show = _Show.item);
  }

  Future<({String front, String back})?> _cardText(int id) async {
    final db = ref.read(appDatabaseProvider);
    final row = await (db.select(db.cards)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    try {
      final v = jsonDecode(row.i18nJson);
      if (v is! Map) return null;
      final t = v[pickLanguage(v.keys.cast<String>(), _lang)];
      if (t is! Map) return null;
      final front = '${t['front'] ?? ''}'.trim(), back = '${t['back'] ?? ''}'.trim();
      return front.isEmpty ? null : (front: front, back: back);
    } on FormatException {
      return null;
    }
  }

  int _restSeen = 0;
  void _noteRest() {
    final rested = _ses!.rested;
    if (rested.length > _restSeen) {
      _restSeen = rested.length;
      _restNote = BrainStrings.of(context).restLine;
    }
  }

  /// A question was answered (one tap on QuickQuestionCard).
  void _answered(bool correct) {
    final pk = _pick!, ses = _ses!, run = _run!;
    _clock.stop();
    final ms = _clock.elapsedMilliseconds;
    final chosen = _chosen;
    final fb = ses.record(pk, correct: correct, timeMs: ms, hintUsed: pk.hint, chosen: chosen?.toString());
    final it = run.ctx.items[pk.item];
    final skill = pk.skill;
    final q = _q!;
    if (fb.explain?.kind == 'misconception' && fb.explain!.misconception != null) {
      run.state.mcSeen(fb.explain!.misconception!, _svc.today);
    }
    if (correct && it != null) {
      for (final mc in it.mc.values.toSet()) {
        run.state.mcRight(mc);
      }
    }
    // stored like any answer (server streak, review) + the picker's rating
    unawaited(ref.read(outboxRepositoryProvider).enqueue('answer', {
      'question_id': q.id,
      'choice': chosen ?? -1,
      'at': DateTime.now().toUtc().toIso8601String(),
    }));
    if (skill != null && run.ctx.states[skill] != null) {
      unawaited(ref.read(brainProvider).planAnswer(
        moduleId: run.moduleId,
        questionId: q.id,
        skillId: skill,
        rating: run.ctx.states[skill]!,
        correct: correct,
        timeMs: ms,
        hintUsed: pk.hint,
        difficulty: it?.difficulty,
        ref: run.data.refOf[pk.item],
      ));
    }
    _noteRest();
    setState(() {
      _correct = correct;
      _explain = fb.explain;
    });
  }

  Future<void> _cardAnswered(bool knew) async {
    final pk = _pick!, ses = _ses!;
    _clock.stop();
    final ms = _clock.elapsedMilliseconds;
    ses.record(pk, correct: knew, timeMs: ms);
    final id = itemNumber(pk.item);
    if (id != null) {
      unawaited(ref.read(progressRepositoryProvider).reviewCard(id, correct: knew, timeMs: ms, source: BrainSource.plan));
    }
    _restNote = null;
    await _advance();
  }

  Future<void> _viewDone() async {
    final pk = _pick!;
    _clock.stop();
    _ses!.record(pk, timeMs: _clock.elapsedMilliseconds);
    _noteRest();
    await _advance();
  }

  Future<void> _next() async {
    _restNote = null;
    await _advance();
  }

  Future<void> _finish() async {
    final ses = _ses!, run = _run!;
    _finished = true;
    _doneS += ses.elapsed;
    _allPicks.addAll(ses.picks);
    final today = _svc.today;
    run.state.recordSession(today, ses.elapsed, quit: false, short: _short);
    if (!_extraMode) run.state.markDone(today);
    // one "knows me" note at most a day, never during a struggle (spec 15)
    final solid = [
      for (final s in run.ctx.skillIds)
        if (run.levelsBefore[s] != 'solid' && run.ctx.levelOfSkill(s).key == 'solid') s,
    ];
    final n = pickNote(
      today,
      notesLog: run.state.notes,
      solidToday: solid,
      mcHistory: run.state.mcHistory,
      struggling: ses.struggling(),
      stream: _svc.stream,
    );
    String? note;
    // advisor 17 Dec: a bad day (under 60 % right) ends with one calm, kind
    // line; never a score, never guilt, and no other note that day
    final answered = [for (final e in ses.log) if (e.correct != null) e.correct!];
    final bad = answered.length >= 3 && answered.where((c) => c).length < 0.6 * answered.length;
    if (bad) {
      note = BrainStrings.of(context).badDay;
    } else if (n != null) {
      final b = BrainStrings.of(context);
      final param = n.param ?? '';
      note = switch (n.key) {
        'skill_solid' => b.noteSolid(run.data.skillTitle(param, b.lang, run.ladder) ?? param),
        'mistake_gone' => b.noteMistake(pickLang(run.misconceptions[param]?.text, b.lang) ?? param),
        _ => b.notePlanStream(param),
      };
      run.state.addNote(today, n.key, n.param);
    }
    await _svc.saveRun(run);
    await _svc.savePicks(_allPicks);
    if (!mounted) return;
    setState(() {
      _note = note;
      _show = _Show.done;
    });
  }

  void _more() {
    _finished = false;
    _restNote = null;
    _startExtra();
    setState(() => _show = _Show.loading);
    unawaited(_advance());
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final accent = fc.subject(subjectForModule(widget.moduleId));
    final Widget body = switch (_show) {
      _Show.loading => const Center(child: CircularProgressIndicator()),
      _Show.nothing => Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Text(b.mapEmpty, textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.textSoft)),
        ),
      ),
      _Show.done => _DoneView(
        note: _note,
        accent: accent,
        onMore: extraAllowed(_run?.state.extrasOn(_svc.today) ?? 2) ? _more : null,
        onHome: () => Navigator.of(context).maybePop(),
      ),
      _Show.item => _item(context, accent),
    };
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('brain-session-close'),
          tooltip: b.stopForNow,
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: _show == _Show.item && _ses != null
            ? ClipRRect(
                borderRadius: BorderRadius.circular(FRadius.pill),
                // calm progress to the finish line: a bar, no numbers, no clock
                child: LinearProgressIndicator(
                  key: const ValueKey('brain-finish-bar'),
                  value: (_ses!.elapsed / _ses!.finishS).clamp(0.0, 1.0),
                  minHeight: 8,
                  color: accent,
                  backgroundColor: fc.surfaceSunken,
                ),
              )
            : null,
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _item(BuildContext context, Color accent) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final pk = _pick!;
    final run = _run!;
    final top = <Widget>[
      if (_restNote != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
          child: Text(_restNote!, key: const ValueKey('brain-rest-line'), style: FType.body.copyWith(color: fc.textSoft)),
        ),
    ];
    switch (pk.kind) {
      case 'question':
        final q = _q!;
        final hint = pk.hint ? run.ladder.hint(pk.skill, b.lang) : null;
        final mc = _explain?.kind == 'misconception' ? run.misconceptions[_explain!.misconception] : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...top,
            if (hint != null) _Panel(key: const ValueKey('brain-hint'), title: b.hint, body: hint, accent: accent),
            Expanded(
              child: QuickQuestionCard(
                key: ValueKey('brain-q-${pk.item}'),
                prompt: q.prompt,
                options: q.options,
                correctIndex: q.correctIndex,
                // a matching misconception replaces the generic explanation (spec 9.8)
                explanation: mc == null ? q.explanation : '',
                language: q.language,
                moduleName: '',
                accent: accent,
                figure: q.figure,
                optionFigures: q.optionFigures,
                onChosen: (i) => _chosen = i,
                onAnswered: _answered,
              ),
            ),
            if (mc != null)
              _Panel(
                key: const ValueKey('brain-misconception'),
                title: b.mixUp,
                body: [?pickLang(mc.text, b.lang), if (pickLang(mc.fix, b.lang) case final f?) '${b.remember}: $f'].join('\n'),
                accent: accent,
              ),
            if (_correct != null)
              Padding(
                padding: const EdgeInsets.all(KSpace.lg),
                child: FilledButton(
                  key: const ValueKey('brain-next'),
                  style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
                  onPressed: _next,
                  child: Text(b.next),
                ),
              ),
          ],
        );
      case 'card':
        final c = _card!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...top,
            Expanded(
              child: FlashCardView(
                key: ValueKey('brain-c-${pk.item}'),
                front: c.front,
                back: c.back,
                language: b.lang,
                moduleName: '',
                accent: accent,
                showRail: false,
                onAnswer: _cardAnswered,
              ),
            ),
          ],
        );
      default:
        final ex = _example;
        return ListView(
          padding: const EdgeInsets.all(KSpace.lg),
          children: [
            ...top,
            if (pk.kind == 'key_idea')
              _Panel(key: const ValueKey('brain-key-idea'), title: b.keyIdea, body: _text ?? '', accent: accent, margin: false)
            else if (ex != null)
              _Panel(
                key: const ValueKey('brain-worked-example'),
                title: b.workedExample,
                body: [ex.problem, for (var i = 0; i < ex.steps.length; i++) '${i + 1}. ${ex.steps[i]}', if (ex.answer != null) '${b.answer}: ${ex.answer}']
                    .join('\n'),
                accent: accent,
                margin: false,
              ),
            const SizedBox(height: KSpace.lg),
            FilledButton(
              key: const ValueKey('brain-got-it'),
              style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
              onPressed: _viewDone,
              child: Text(b.gotIt),
            ),
          ],
        );
    }
  }
}

class _Panel extends StatelessWidget {
  const _Panel({super.key, required this.title, required this.body, required this.accent, this.margin = true});

  final String title, body;
  final Color accent;
  final bool margin;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      margin: margin ? const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm) : EdgeInsets.zero,
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.tint(accent),
        borderRadius: BorderRadius.circular(KRadius.button),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: FType.label.copyWith(color: fc.readable(accent))),
          const SizedBox(height: 4),
          Text(body, style: FType.body.copyWith(color: fc.text)),
        ],
      ),
    );
  }
}

/// "Done for today": a small one-shot burst, the note, "A bit more" (max 2
/// a day) and Home. Nothing starts by itself.
class _DoneView extends StatelessWidget {
  const _DoneView({required this.note, required this.accent, required this.onMore, required this.onHome});

  final String? note;
  final Color accent;
  final VoidCallback? onMore;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    return Stack(
      children: [
        ListView(
          key: const ValueKey('brain-done'),
          padding: const EdgeInsets.all(KSpace.xl),
          children: [
            const SizedBox(height: KSpace.xl),
            Icon(Icons.check_circle_rounded, size: 72, color: accent),
            const SizedBox(height: KSpace.md),
            Text(b.doneForToday, textAlign: TextAlign.center, style: FType.display.copyWith(color: fc.text)),
            const SizedBox(height: KSpace.sm),
            Text(b.doneBody, textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.textSoft)),
            if (note != null) ...[
              const SizedBox(height: KSpace.lg),
              Text(note!, key: const ValueKey('brain-note'), textAlign: TextAlign.center, style: FType.bodyStrong.copyWith(color: fc.text)),
            ],
            const SizedBox(height: KSpace.xl),
            if (onMore != null)
              OutlinedButton(
                key: const ValueKey('brain-more'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: onMore,
                child: Text(b.aBitMore),
              ),
            const SizedBox(height: KSpace.sm),
            FilledButton(
              key: const ValueKey('brain-home'),
              style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
              onPressed: onHome,
              child: Text(b.backHome),
            ),
          ],
        ),
        const Positioned.fill(child: IgnorePointer(child: CelebrationBurst(style: 'confetti'))),
      ],
    );
  }
}
