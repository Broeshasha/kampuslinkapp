import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/plan_core.dart';
import '../../brain/planner.dart' show DaySegment, daySession, doneLine, extraAllowed, extraBlocks, focusCredit;
import '../../brain/recap_notes.dart' show pickNote;
import '../../brain/skill_levels.dart' show SkillLevelName;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/assess/assess_providers.dart' show examIndexProvider;
import '../../data/brain/brain_service.dart' show BrainSource;
import '../../data/learning/learning_providers.dart' show optionSeedProvider, quizRepositoryProvider;
import '../../data/learning/quiz_repository.dart' show QuizQuestion;
import '../../data/lessons/lesson_content.dart' show pickLanguage;
import '../../data/providers.dart' show appDatabaseProvider, outboxRepositoryProvider, progressRepositoryProvider;
import '../../ui/celebration_burst.dart';
import '../../ui/fhemt/tokens.dart';
import '../assess/exam_pages.dart' show ExamListPage;
import '../home/flash_card.dart';
import '../home/quick_question_card.dart';
import '../video/video_pages.dart' show WatchWhyButton;
import '../../data/prompts/play_review.dart' show playReviewProvider;
import '../prompts/play_review_moment.dart';
import 'brain_strings.dart';
import '../../core/errors/failure_mapper.dart';
import '../../core/errors/background.dart';
import '../../core/logging/logger.dart';
import '../../ui/states.dart';

/// What one brain session shows now.
enum _Show { loading, item, done, nothing, failed }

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
  bool _calm = false;
  bool _short = false;
  bool _extraMode = false;
  bool _finished = false;

  /// Seconds of the sessions already over today in this page (earlier
  /// segments of the day plan, the plan before "a bit more").
  double _doneS = 0;
  final _clock = Stopwatch();
  final List<Pick> _allPicks = [];
  late final BrainPlanService _svc = ref.read(brainPlanServiceProvider);

  /// The day plan (spec 10.7): its segments run in order, one module each,
  /// on ONE plan state shared by every module's run.
  TodayPlan? _plan;
  int _seg = 0;
  double _planElapsed = 0; // seconds of the plan's finished segments
  late int _module = widget.moduleId;
  final Map<int, BrainRun?> _runs = {};
  BrainPlanState? _state;

  /// The day's answers so far in this page (safe item across segments, 9.7).
  final List<bool> _answers = [];
  final Set<String> _rested = {};

  @override
  void initState() {
    super.initState();
    unawaited(_safeLoad());
  }

  @override
  void dispose() {
    // left before the finish line: a quit (spec 10.3), no reproach anywhere
    final ses = _ses, run = _run, st = _state;
    if (!_finished && ses != null && run != null && st != null && _doneS + ses.elapsed > 0) {
      _record(st, _doneS + ses.elapsed, quit: !_extraMode);
      _logFocus(st);
      unawaited(_svc.saveRun(run));
      unawaited(_svc.savePicks([..._allPicks, ...ses.picks]));
    }
    super.dispose();
  }

  /// The run of [module] (loaded once per page; null = not usable here).
  Future<BrainRun?> _runOf(int module) async {
    if (_runs.containsKey(module)) return _runs[module];
    final run = await (widget.runOverride ?? () => _svc.run(module, state: _state))();
    _state ??= run?.state;
    return _runs[module] = run;
  }

  Object? _error;

  /// Polish 5: a local read that throws never leaves an endless spinner.
  Future<void> _safeLoad() async {
    try {
      await _load();
    } catch (e, st) {
      appLog.error(e, st, reason: 'brain session load');
      if (mounted) {
        setState(() {
          _error = e;
          _show = _Show.failed;
        });
      }
    }
  }

  void _retryLoad() {
    setState(() {
      _error = null;
      _show = _Show.loading;
    });
    unawaited(_safeLoad());
  }

  Future<void> _load() async {
    if (widget.runOverride == null) _state = await readPlanState(_svc.db);
    final cached = widget.extra ? null : await _svc.cachedPlan();
    if (!mounted) return;
    final segs = cached?.dayPlan?.segments ?? const <DaySegment>[];
    if (cached != null && segs.isNotEmpty && !(_state?.doneOn(_svc.today) ?? false)) {
      _plan = cached;
      _short = cached.plan.short;
      if (await _startSegment(0)) return _advance();
    }
    if (!await _startExtra(count: false)) {
      if (mounted) setState(() => _show = _Show.nothing);
      return;
    }
    await _advance();
  }

  /// Starts segment [i] of the day plan (or the next usable one). false = none left.
  Future<bool> _startSegment(int i) async {
    final plan = _plan!, segs = plan.dayPlan!.segments;
    for (var k = i; k < segs.length; k++) {
      final m = int.tryParse(segs[k].module);
      final run = m == null ? null : await _runOf(m);
      if (run == null) continue;
      _seg = k;
      _run = run;
      _module = m!;
      _ses = daySession(run.ctx, segs[k], _planElapsed, plan.dayPlan!.finishS,
          last: k == segs.length - 1, carry: _answers);
      return true;
    }
    return false;
  }

  /// "A bit more" (spec 10.5 + 10.7): 5 minutes, mixed, on the day's next
  /// focus module. false = nothing to work on.
  Future<bool> _startExtra({bool count = true}) async {
    final st = _state;
    final today = _svc.today;
    final n = st?.extrasOn(today) ?? 0;
    final extras = (await _svc.cachedPlan())?.extras ?? const <int>[];
    final m = n < extras.length ? extras[n] : (_plan?.moduleId ?? widget.moduleId);
    final run = await _runOf(m) ?? await _runOf(widget.moduleId);
    if (run == null) return false;
    if (count) {
      // the last session's seconds and picks were counted by _finish
      _state!.addExtra(today);
      _state!.logFocus(today, run.moduleId, extraBlocks().$2, extra: true);
    }
    _run = run;
    _module = run.moduleId;
    _extraMode = true;
    final (blocks, s) = extraBlocks();
    final k = planParams.safeAfterMisses;
    _ses = PlanSession(run.ctx, blocks, s,
        mode: 'extra', carry: _answers.length > k ? _answers.sublist(_answers.length - k) : _answers);
    return true;
  }

  /// Today's done seconds go to the plan history (spec 10.3) once: [total] =
  /// all seconds of this page so far, only the part not yet recorded is added.
  double _recordedS = 0;

  /// New cards learned in this page (learn-block cards answered) / already
  /// recorded: the history's "new" (backlog safety valve, advisor 17 Dec evening).
  int _newLearned = 0, _newRecorded = 0;
  void _record(BrainPlanState st, double total, {required bool quit}) {
    final add = total - _recordedS;
    if (add <= 0) return;
    st.recordSession(_svc.today, add, quit: quit, short: _short, newCards: _newLearned - _newRecorded);
    _recordedS = total;
    _newRecorded = _newLearned;
  }

  /// The plan's focus credit (spec 10.7): its PLANNED finish line, once a day,
  /// split over its focus modules (2 when the plan is 30 minutes or more).
  void _logFocus(BrainPlanState st) {
    final day = _plan?.dayPlan;
    if (_extraMode || day == null) return;
    st.logPlanFocus(_svc.today, {
      for (final e in focusCredit(day).entries)
        if (int.tryParse(e.key) case final int m) m: e.value,
    });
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
      if (pk == null) return _segmentOver();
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
    _rested.addAll(rested);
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
    _answered1(correct);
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
    inBackground(ref.read(outboxRepositoryProvider).enqueue('answer', {
      'question_id': q.id,
      'choice': chosen ?? -1,
      'at': DateTime.now().toUtc().toIso8601String(),
    }), 'brain answer');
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
    _answered1(knew);
    if (pk.group == 'learn') _newLearned++; // a new card of the learn block
    final id = itemNumber(pk.item);
    if (id != null) {
      inBackground(ref.read(progressRepositoryProvider).reviewCard(id, correct: knew, timeMs: ms, source: BrainSource.plan), 'brain card');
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

  /// One answer of the day (done line 10.4, safe item across segments 9.7).
  void _answered1(bool correct) {
    _answers.add(correct);
    _state?.addAnswer(_svc.today, correct);
  }

  /// A session is over: the next segment of the day plan, else "Done for today".
  Future<void> _segmentOver() async {
    final ses = _ses!, prev = _run!, plan = _plan;
    final segs = plan?.dayPlan?.segments ?? const <DaySegment>[];
    if (!_extraMode && plan != null && ses.ended == 'plan_done' && _seg + 1 < segs.length) {
      final elapsed = _planElapsed + ses.elapsed;
      if (elapsed < plan.dayPlan!.finishS) {
        final before = _planElapsed;
        _planElapsed = elapsed;
        if (await _startSegment(_seg + 1)) {
          _doneS += ses.elapsed;
          _allPicks.addAll(ses.picks);
          _rested.addAll(ses.rested);
          if (!identical(prev, _run)) await _svc.saveRun(prev);
          _restSeen = 0;
          return _advance();
        }
        _planElapsed = before;
      }
    }
    return _finish();
  }

  Future<void> _finish() async {
    final ses = _ses!, run = _run!, st = _state ?? run.state;
    _finished = true;
    _doneS += ses.elapsed;
    _allPicks.addAll(ses.picks);
    _rested.addAll(ses.rested);
    final today = _svc.today;
    _record(st, _doneS, quit: false);
    if (!_extraMode) {
      st.markDone(today);
      _logFocus(st);
    }
    // one "knows me" note at most a day, never during a struggle (spec 15)
    final runs = [for (final r in _runs.values) ?r];
    final solid = [
      for (final r in runs)
        for (final s in r.ctx.skillIds)
          if (r.levelsBefore[s] != 'solid' && r.ctx.levelOfSkill(s).key == 'solid') s,
    ];
    final struggling = ses.struggling();
    final n = pickNote(
      today,
      notesLog: st.notes,
      solidToday: solid,
      mcHistory: st.mcHistory,
      struggling: struggling,
      stream: _svc.stream,
    );
    String? note;
    // spec 10.4 (advisor 17 Dec): a bad day ends with one calm, kind line
    // (in place of the usual body); never a score, a number or guilt, and no
    // other note that day
    final b = BrainStrings.of(context);
    final calm = doneLine(st.answersOn(today), struggling: struggling, restedToday: _rested.isNotEmpty) == 'done_calm';
    if (!calm && n != null) {
      final param = n.param ?? '';
      String? title;
      for (final r in runs) {
        title ??= r.data.skills.any((s) => s.skill.id == param) ? r.data.skillTitle(param, b.lang, r.ladder) : null;
      }
      String? mc;
      for (final r in runs) {
        mc ??= pickLang(r.misconceptions[param]?.text, b.lang);
      }
      note = switch (n.key) {
        'skill_solid' => b.noteSolid(title ?? param),
        'mistake_gone' => b.noteMistake(mc ?? param),
        _ => b.notePlanStream(param),
      };
      st.addNote(today, n.key, n.param);
    }
    for (final r in runs) {
      if (!identical(r, run)) await _svc.saveRun(r);
    }
    await _svc.saveRun(run);
    await _svc.savePicks(_allPicks);
    if (!mounted) return;
    unawaited(ref.read(playReviewProvider).sessionDone());
    setState(() {
      _note = note;
      _calm = calm;
      _show = _Show.done;
    });
    // the "done" screen is on: a good session may call Google's rating sheet
    if (!calm && goodScore(_answers.where((a) => a).length, _answers.length)) {
      unawaited(maybeAskReview(context, ref));
    }
  }

  Future<void> _more() async {
    _finished = false;
    _restNote = null;
    setState(() => _show = _Show.loading);
    if (!await _startExtra()) {
      _finished = true;
      if (mounted) setState(() => _show = _Show.done);
      return;
    }
    await _advance();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final accent = fc.subject(subjectForModule(_module));
    final Widget body = switch (_show) {
      // never an endless spinner: after 5 s words + Try again
      _Show.loading => LoadingView(onRetry: _retryLoad),
      _Show.failed => ErrorView(failure: mapError(_error ?? 'load'), onRetry: _retryLoad),
      _Show.nothing => Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Text(b.mapEmpty, textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.textSoft)),
        ),
      ),
      _Show.done => _DoneView(
        note: _note,
        calm: _calm,
        accent: accent,
        onMore: extraAllowed(_state?.extrasOn(_svc.today) ?? 2) ? () => unawaited(_more()) : null,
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
                  value: _progress(_ses!),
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

  /// Progress to the day's finish line (a day plan: all its segments).
  double _progress(PlanSession ses) {
    final done = _extraMode ? ses.elapsed : _planElapsed + ses.elapsed;
    final all = _extraMode ? ses.finishS : _planElapsed + ses.finishS;
    return all <= 0 ? 1.0 : (done / all).clamp(0.0, 1.0);
  }

  Widget _item(BuildContext context, Color accent) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final pk = _pick!;
    final run = _run!;
    // bac mode (advisor 17 Dec evening): the optional practice offers ONE
    // button to the module's past bac papers, only when it has some
    final pastPaper = !_extraMode &&
        (_ses?.currentBlock?.pastPaper ?? false) &&
        (ref.watch(examIndexProvider(_module)).value?.isNotEmpty ?? false);
    final top = <Widget>[
      if (pastPaper)
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
          child: OutlinedButton.icon(
            key: const ValueKey('brain-past-paper'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            icon: const Icon(Icons.assignment_outlined, size: 18),
            label: Text(b.pastPaper),
            onPressed: () => Navigator.of(context, rootNavigator: true)
                .push<void>(MaterialPageRoute(builder: (_) => ExamListPage(moduleId: _module))),
          ),
        ),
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
                questionId: q.id,
                shuffleSeed: ref.read(optionSeedProvider),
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
            // Videos (phase D): "Watch why (30s)" when a mistake video exists
            if (mc != null && _explain?.misconception != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                child: WatchWhyButton(misconception: _explain!.misconception!, moduleId: run.moduleId),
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
  const _DoneView({required this.note, this.calm = false, required this.accent, required this.onMore, required this.onHome});

  final String? note;

  /// A bad day (spec 10.4): the calm line replaces the usual body.
  final bool calm;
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
            Text(
              calm ? b.doneCalm : b.doneBody,
              key: ValueKey(calm ? 'brain-done-calm' : 'brain-done-body'),
              textAlign: TextAlign.center,
              style: FType.body.copyWith(color: fc.textSoft),
            ),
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
