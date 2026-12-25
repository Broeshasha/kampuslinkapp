import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/placement.dart';
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import '../../data/learning/learning_providers.dart' show optionSeedProvider;
import '../../ui/fhemt/tokens.dart';
import '../home/quick_question_card.dart';
import 'brain_strings.dart';
import '../../core/errors/failure_mapper.dart';
import '../../core/logging/logger.dart';
import '../../ui/states.dart';
import '../../ui/fhemt/celebrate.dart' show WinMoment;
import '../../ui/fhemt/fhemt_strings.dart' show FhemtStrings;

/// One subject of the placement: its bac coefficient, its modules, its bank.
class PlacementSubject {
  const PlacementSubject(this.key, this.coef, this.modules, this.bank);
  final String key;
  final int coef;
  final List<int> modules;
  final List<PlacementQuestion> bank;
}

/// The stream's subjects (bac_subjects: brain_config's when set, else app_config's;
/// BrainPlanService.config merges them) with their placement banks (CDN
/// `v2/brain/<subject>/placement.json`). No bank anywhere = no placement at all.
Future<List<PlacementSubject>> loadPlacementSubjects(BrainPlanService svc) async {
  final cfg = svc.config();
  final stream = '${cfg.me['bac_stream'] ?? ''}'.toLowerCase();
  final all = cfg.config['bac_subjects'];
  final list = all is Map && all[stream] is List ? all[stream] as List : const [];
  final stored = await svc.storedModules();
  final out = <PlacementSubject>[];
  final groups = <(String, int, List<int>)>[
    for (final e in list)
      if (e is Map && e['modules'] is List)
        ('${e['key'] ?? ''}', e['coef'] is num ? (e['coef'] as num).toInt() : 1, [
          for (final m in e['modules'] as List) if (m is num) m.toInt(),
        ]),
  ];
  // advisor 17 Dec: only the stream's MAIN subjects (official coefficient
  // >= 3, brain_config / app_config bac_subjects); no official data (TM) = no placement,
  // every subject then starts from the prior and learns quickly
  for (final (key, coef, modules) in groups) {
    if (coef < placementMainCoef || !modules.any(stored.contains)) continue;
    final bank = <PlacementQuestion>[];
    final done = <String>{};
    for (final m in modules) {
      final subject = brainSubjectOf(m);
      if (subject == null || !done.add(subject)) continue;
      for (final q in await svc.cdn.placementBank(subject)) {
        final id = q['id'];
        if (id is! String) continue;
        bank.add(PlacementQuestion(
          id: '$subject:$id',
          cluster: '${q['cluster'] ?? subject}',
          skill: q['skill_id'] as String?,
          difficulty: (q['difficulty'] as num?)?.toInt(),
          data: q,
        ));
      }
    }
    if (bank.isNotEmpty) out.add(PlacementSubject(key, coef, modules, bank));
  }
  return out;
}

/// Brain V1 stage 2 placement (spec 11): 10 questions, skippable at every
/// moment, "We'll start you here" at the end, never a score. Offered once
/// (Home card line), from the skill map, and once per term as a re-check.
class PlacementPage extends ConsumerStatefulWidget {
  const PlacementPage({super.key, this.recheck = false, this.subjectsOverride});

  final bool recheck;

  /// Tests: the subjects without a database / CDN.
  final List<PlacementSubject>? subjectsOverride;

  @override
  ConsumerState<PlacementPage> createState() => _PlacementPageState();
}

enum _Stage { loading, intro, question, result, none, failed }

class _PlacementPageState extends ConsumerState<PlacementPage> {
  _Stage _stage = _Stage.loading;
  List<PlacementSubject> _subjects = const [];
  Placement? _pl;
  PlacementQuestion? _q;

  /// Where each subject starts (polish 11: shown in words on the result).
  Map<String, double> _results = const {};
  bool? _correct;
  late final BrainPlanService _svc = ref.read(brainPlanServiceProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Object? _error;

  Future<void> _load() async {
    try {
      final subs = widget.subjectsOverride ?? await loadPlacementSubjects(_svc);
      if (!mounted) return;
      setState(() {
        _subjects = subs;
        _stage = subs.isEmpty ? _Stage.none : _Stage.intro;
      });
    } catch (e, st) {
      // polish 5: never an endless spinner
      appLog.error(e, st, reason: 'placement load');
      if (mounted) {
        setState(() {
          _error = e;
          _stage = _Stage.failed;
        });
      }
    }
  }

  void _retryLoad() {
    setState(() => _stage = _Stage.loading);
    unawaited(_load());
  }

  void _begin() {
    final pl = Placement([for (final s in _subjects) (s.key, s.coef)], {for (final s in _subjects) s.key: s.bank});
    _pl = pl;
    _nextQ();
  }

  void _nextQ() {
    final q = _pl!.next();
    if (q == null) {
      unawaited(_end());
      return;
    }
    setState(() {
      _q = q;
      _correct = null;
      _stage = _Stage.question;
    });
  }

  /// "Skip, I'll start normally": subjects with an answer still get a result.
  Future<void> _skip() async {
    final pl = _pl;
    if (pl == null || pl.answered == 0) {
      await _dismiss();
      if (mounted) Navigator.of(context).maybePop();
      return;
    }
    pl.skip();
    await _end();
  }

  Future<void> _dismiss() async {
    if (widget.subjectsOverride != null) return;
    final st = await readPlanState(_svc.db);
    st.placementDismissed();
    await writePlanState(_svc.db, st);
  }

  Future<void> _end() async {
    final pl = _pl!;
    final results = pl.result();
    _results = results;
    if (widget.subjectsOverride == null) {
      final today = _svc.today;
      final now = _svc.now();
      for (final s in _subjects) {
        final theta = results[s.key];
        if (theta == null) continue;
        for (final m in s.modules) {
          final states = await _svc.brain.skillStates(m);
          final data = await loadBrainModule(_svc.db, m);
          final skills = {for (final k in data.skills) k.skill.id, ...states.keys};
          applyPlacement(states, skills, theta, today, recheck: widget.recheck);
          await _svc.brain.putSkillStates(m, states);
        }
      }
      final st = await readPlanState(_svc.db);
      st.placementDone(today, (now.year, now.month), results);
      await writePlanState(_svc.db, st);
    }
    if (mounted) setState(() => _stage = _Stage.result);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final accent = fc.brand;
    final skip = TextButton(
      key: const ValueKey('placement-skip'),
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: fc.textSoft),
      onPressed: _skip,
      child: Text(b.skipStart),
    );
    final Widget body = switch (_stage) {
      _Stage.loading => LoadingView(onRetry: _retryLoad),
      _Stage.failed => ErrorView(failure: mapError(_error ?? 'load'), onRetry: _retryLoad),
      _Stage.none => Center(child: Text(b.mapEmpty, style: FType.body.copyWith(color: fc.textSoft))),
      _Stage.intro => ListView(
        padding: const EdgeInsets.all(KSpace.xl),
        children: [
          Text(widget.recheck ? b.recheck : b.placementTitle, style: FType.display.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          Text(b.placementIntro, style: FType.body.copyWith(color: fc.textSoft)),
          const SizedBox(height: KSpace.xl),
          FilledButton(
            key: const ValueKey('placement-start'),
            style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
            onPressed: _begin,
            child: Text(b.letsGo),
          ),
          const SizedBox(height: KSpace.sm),
          skip,
        ],
      ),
      _Stage.question => _question(context, accent, skip),
      _Stage.result => Stack(children: [ListView(
        key: const ValueKey('placement-result'),
        padding: const EdgeInsets.all(KSpace.xl),
        children: [
          Icon(Icons.flag_rounded, size: 64, color: accent),
          const SizedBox(height: KSpace.md),
          Text(b.startHere, textAlign: TextAlign.center, style: FType.display.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          Text(b.startHereBody, textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.textSoft)),
          // polish 11: a real result, per subject, in calm words (never a score)
          const SizedBox(height: KSpace.lg),
          for (final sub in _subjects)
            if (_results.containsKey(sub.key))
              Padding(
                padding: const EdgeInsets.only(bottom: KSpace.sm),
                child: _SubjectStart(subject: sub, theta: _results[sub.key]!, lang: b.lang),
              ),
          const SizedBox(height: KSpace.lg),
          FilledButton(
            key: const ValueKey('placement-done'),
            style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(b.backHome),
          ),
        ],
      ),
      // only after answering (a skip shows the calm text, no party)
      if (_results.isNotEmpty) const WinMoment(),
      ]),
    };
    return Scaffold(appBar: AppBar(), body: SafeArea(child: body));
  }

  Widget _question(BuildContext context, Color accent, Widget skip) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final q = _q!;
    final d = q.data ?? const <String, dynamic>{};
    final options = [for (final o in (d['options'] is List ? d['options'] as List : const [])) pickLang(o, b.lang) ?? ''];
    final correct = (d['correct_index'] as num?)?.toInt() ?? 0;
    final pl = _pl!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FRadius.pill),
            child: LinearProgressIndicator(
              value: pl.total == 0 ? 0 : pl.answered / pl.total,
              minHeight: 6,
              color: accent,
              backgroundColor: fc.surfaceSunken,
            ),
          ),
        ),
        const SizedBox(height: KSpace.sm),
        Expanded(
          child: QuickQuestionCard(
            key: ValueKey('placement-q-${q.id}'),
            prompt: pickLang(d['prompt'], b.lang) ?? '',
            options: options,
            correctIndex: correct,
            explanation: pickLang(d['explanation'], b.lang) ?? '',
            language: b.lang,
            moduleName: '',
            accent: accent,
            // the bank's ids are text: they go into the seed
            questionId: 0,
            shuffleSeed: '${ref.read(optionSeedProvider)}:${q.id}',
            onAnswered: (ok) {
              pl.record(q, ok);
              setState(() => _correct = ok);
            },
          ),
        ),
        if (_correct != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: FilledButton(
              key: const ValueKey('placement-next'),
              style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
              onPressed: _nextQ,
              child: Text(b.next),
            ),
          ),
        Padding(padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm), child: skip),
      ],
    );
  }
}

/// One subject on the placement result: its name and where we start, in
/// words (ar / fr / en, NEEDS NATIVE CHECK). No number, no score.
class _SubjectStart extends StatelessWidget {
  const _SubjectStart({required this.subject, required this.theta, required this.lang});

  final PlacementSubject subject;
  final double theta;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    String t(String ar, String fr, String en) => switch (lang) { 'ar' => ar, 'fr' => fr, _ => en };
    final fs = subject.modules.isEmpty ? null : subjectForModule(subject.modules.first);
    final name = fs == null ? subject.key : FhemtStrings.of(context).subjectName(fs);
    final (icon, words) = theta < -0.5
        ? (Icons.foundation_rounded, t('نبدأ من الأساسيات', 'On commence par les bases', 'We start with the basics'))
        : theta > 0.5
            ? (Icons.trending_up_rounded, t('نبدأ من مستوى متقدم', 'On commence plus loin', 'We start further on'))
            : (Icons.flag_rounded, t('نبدأ من الوسط', 'On commence au milieu', 'We start in the middle'));
    final accent = fs == null ? fc.brand : fc.subject(fs);
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(color: fc.surface, borderRadius: BorderRadius.circular(KRadius.card)),
      child: Row(
        children: [
          Icon(icon, color: accent),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: FType.bodyStrong.copyWith(color: fc.text)),
                Text(words, style: FType.small.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
