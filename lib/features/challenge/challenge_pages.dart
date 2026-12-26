import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../brain/brain_recap.dart' show showBrainRecap;
import '../../core/analytics/analytics.dart';
import '../../core/config/phase2_flags.dart' show phase2FlagsProvider;
import '../../core/theme/tokens.dart';
import '../../data/catalog/catalog.dart' show catalogValueProvider;
import '../../data/challenge/challenge_repository.dart';
import '../../data/brain/brain_service.dart' show BrainSource;
import '../../data/core_loop/core_loop_repository.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart' show pickText;
import '../../ui/fhemt/motion.dart' show Pressable;
import '../../ui/fhemt/tokens.dart';
import '../../data/unlock/unlock_stages.dart';
import '../../ui/states.dart' show LoadingView;
import '../daily5/fhemt_frame.dart';
import '../prompts/play_review_moment.dart';
import 'challenge_share.dart';
import '../../ui/responsive.dart';
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../notif_v2/notif_ask.dart';
import '../../core/errors/background.dart';
import '../../core/logging/logger.dart';
import '../../ui/states.dart';
import '../../ui/fhemt/celebrate.dart' show WinMoment;

/// The create screen for a lesson's chapter (end of lesson).
String challengeRouteFor(int moduleId, String? unitJson) {
  var chapter = 1;
  try {
    final u = jsonDecode(unitJson ?? '{}');
    if (u is Map && u['number'] is int) chapter = u['number'] as int;
  } catch (_) {}
  return '/challenge/new?subject=${subjectForModule(moduleId).name}&chapter=$chapter';
}

String _err(FhemtStrings s, Object e) => switch (e) {
  ChallengeException(code: 'offline') => s.challengeNeedsNet,
  ChallengeException(code: 'expired') => s.challengeEnded,
  _ => s.tryAgainError,
};

// ---------------------------------------------------------------- create

/// The lengths the student can choose: 5 / 10, plus 20 / 30 / 40 once the
/// kl-challenge Worker accepts them (switch p2_challenge_40).
final challengeSizeOptionsProvider = Provider<List<int>>(
  (ref) => ref.watch(phase2FlagsProvider).challengeBig
      ? challengeSizes
      : [
          for (final n in challengeSizes)
            if (challengeSizeAccepted(n, big: false)) n,
        ],
);

/// The fixed title (no free text) for a challenge: one chapter, a mix, a
/// quick round, or the default.
String challengeTitleFor({
  required bool mixed,
  required int topics,
  required int size,
}) => mixed
    ? 'bac_warmup'
    : topics == 1
    ? 'chapter_check'
    : size == 5
    ? 'quick_five'
    : 'beat_me';

/// «تحدَّ صديقًا» (founder 9 Dec): 3 short steps on one screen - 1 subject
/// (or Mixed = all my subjects), 2 chapters (multi-select, «All topics»),
/// 3 number of questions - and the Play button always at the bottom.
/// Questions are picked on this phone from the downloaded, reviewed lessons;
/// play first; then send the link. No free text anywhere.
class ChallengeCreatePage extends ConsumerStatefulWidget {
  const ChallengeCreatePage({super.key, this.subject, this.chapter});

  final String? subject;
  final int? chapter;

  @override
  ConsumerState<ChallengeCreatePage> createState() =>
      _ChallengeCreatePageState();
}

class _ChallengeCreatePageState extends ConsumerState<ChallengeCreatePage> {
  /// Chapters with usable questions, and those questions (my language).
  Map<ChallengeChapter, List<PickedQuestion>>? _pools;
  FSubject? _subject; // null = Mixed
  final Set<ChallengeChapter> _topics = {}; // empty = all topics
  int _size = 10;
  List<PickedQuestion>? _picked;
  String _title = challengeTitles.first;
  Challenge? _made;
  int _score = 0;
  bool _busy = false;
  String? _error;
  bool _loading = false;
  final _clock = Stopwatch();
  final _rnd = Random();

  ChallengeRepository get _repo => ref.read(challengeRepositoryProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) return;
    _loading = true;
    unawaited(_load(FhemtStrings.of(context).lang));
  }

  Future<void> _load(String lang) async {
    final ids = <int>[
      for (final m in ref.read(catalogValueProvider)?.modules ?? const []) m.id,
    ];
    final pools = <ChallengeChapter, List<PickedQuestion>>{};
    try {
      for (final c in await _repo.chapters(ids)) {
        final qs = await _repo.questionsOf(c, lang);
        if (qs.isNotEmpty) pools[c] = qs;
      }
    } catch (e, st) {
      // polish 5: a failed read never leaves the setup spinning
      appLog.error(e, st, reason: 'challenge setup');
    }
    if (!mounted) return;
    setState(() {
      _pools = pools;
      // from a lesson: its subject and chapter; else (or unknown) Mixed
      _subject = _subjects.where((x) => x.name == widget.subject).firstOrNull;
      _topics.addAll(
        pools.keys.where(
          (c) => c.subject == _subject && c.number == widget.chapter,
        ),
      );
    });
  }

  /// My subjects that have questions, in the app's subject order.
  List<FSubject> get _subjects =>
      {for (final c in (_pools ?? const {}).keys) c.subject}.toList()
        ..sort((a, b) => a.index.compareTo(b.index));

  List<ChallengeChapter> get _chaptersOfSubject => [
    for (final c in (_pools ?? const {}).keys)
      if (c.subject == _subject) c,
  ];

  /// Where the questions come from, evenly: one group per subject (Mixed),
  /// else one per chosen chapter.
  List<List<PickedQuestion>> get _groups {
    final pools = _pools ?? const {};
    if (_subject == null) {
      return [
        for (final s in _subjects)
          [
            for (final e in pools.entries)
              if (e.key.subject == s) ...e.value,
          ],
      ];
    }
    return [
      for (final c in _topics.isEmpty ? _chaptersOfSubject : _topics) ?pools[c],
    ];
  }

  int get _available => _groups.fold(0, (a, g) => a + g.length);

  bool get _big => ref
      .read(challengeSizeOptionsProvider)
      .any((n) => !challengeSizeAccepted(n, big: false));

  int get _effective => challengeEffectiveSize(_size, _available, big: _big);

  void _pickSubject(FSubject? s) {
    if (s == _subject) return;
    setState(() {
      _subject = s;
      _topics.clear();
      _error = null;
    });
  }

  void _toggleTopic(ChallengeChapter? c) {
    setState(() {
      _error = null;
      if (c == null) {
        _topics.clear();
      } else if (!_topics.remove(c)) {
        _topics.add(c);
        // every chapter chosen = all topics
        if (_topics.length == _chaptersOfSubject.length) _topics.clear();
      }
    });
  }

  void _start() {
    final n = _effective;
    if (n == 0) return;
    final picked = spreadPick(_groups, n, _rnd);
    _title = challengeTitleFor(
      mixed: _subject == null,
      topics: _topics.length,
      size: picked.length,
    );
    Analytics.log('challenge_started');
    _clock
      ..reset()
      ..start();
    setState(() {
      _error = null;
      _picked = picked;
    });
  }

  Future<void> _finish(List<int> answers) async {
    _clock.stop();
    final picked = _picked!;
    final games = [for (final p in picked) p.game];
    _score = [
      for (var i = 0; i < answers.length && i < games.length; i++)
        if (answers[i] == games[i].correct) 1,
    ].length;
    // the answers count like any other (streak, review)
    inBackground(
      ref
          .read(coreLoopRepositoryProvider)
          .recordAnswers(games, answers, source: BrainSource.challenge),
      'challenge answers',
    );
    // Brain V1 stage 2: one kind recap line (brain on only; score unchanged)
    unawaited(showBrainRecap(context, ref, [
      for (var i = 0; i < answers.length && i < games.length; i++) (games[i].questionId, answers[i] == games[i].correct),
    ]));
    await _send();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final c = await _repo.create(
        title: _title,
        subject: _subject ?? FSubject.general,
        chapter: _subject != null && _topics.length == 1
            ? _topics.single.number
            : null,
        picked: _picked!,
        score: _score,
        seconds: _clock.elapsed.inSeconds,
      );
      Analytics.log('challenge_created', {'size': _picked!.length});
      if (mounted) setState(() => _made = c);
    } catch (e) {
      if (mounted) setState(() => _error = _err(FhemtStrings.of(context), e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final made = _made;
    final picked = _picked;
    final Widget body;
    if (made != null) {
      body = ChallengeShareView(challenge: made, score: _score);
    } else if (picked != null && _error == null && !_busy) {
      body = QuizGameView(
        mode: GameMode.daily5,
        autoAdvance: false,
        questions: [for (final p in picked) p.game],
        onAnswers: (a, _) => _finish(a),
      );
    } else if (picked != null) {
      // played: sending (or offline: try again)
      body = _Message(
        text: _error ?? '',
        busy: _busy,
        action: _error == null ? null : (s.sendChallenge, _send),
      );
    } else if (_pools == null) {
      // after 5 s words + Try again
      body = LoadingView(onRetry: () => unawaited(_load(s.lang)));
    } else {
      final effective = _effective;
      body = _Setup(
        subjects: _subjects,
        subject: _subject,
        chapters: _chaptersOfSubject,
        topics: _topics,
        sizes: ref.watch(challengeSizeOptionsProvider),
        size: _size,
        available: _available,
        effective: effective,
        error: _error,
        onSubject: _pickSubject,
        onTopic: _toggleTopic,
        onSize: (n) => setState(() => _size = n),
        onStart: effective == 0 ? null : _start,
      );
    }
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(s.challengeFriend)),
        // tablets / laptops: a centred column (phones: unchanged)
        body: SafeArea(child: ResponsivePage(child: body)),
      ),
    );
  }
}

/// The 3 steps (they scroll) above the Play button (fixed at the bottom).
class _Setup extends StatelessWidget {
  const _Setup({
    required this.subjects,
    required this.subject,
    required this.chapters,
    required this.topics,
    required this.sizes,
    required this.size,
    required this.available,
    required this.effective,
    required this.error,
    required this.onSubject,
    required this.onTopic,
    required this.onSize,
    required this.onStart,
  });

  final List<FSubject> subjects;
  final FSubject? subject; // null = Mixed
  final List<ChallengeChapter> chapters;
  final Set<ChallengeChapter> topics;
  final List<int> sizes;
  final int size, available, effective;
  final String? error;
  final ValueChanged<FSubject?> onSubject;
  final ValueChanged<ChallengeChapter?> onTopic;
  final ValueChanged<int> onSize;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final fc = context.fc;
    final soft = FType.body.copyWith(color: fc.textSoft);
    // calm words when the challenge is shorter than asked, never a failure
    final String? note = effective == 0
        ? s.challengeNoQuestions
        : effective >= size
        ? null
        : available < size && effective == available
        ? s.challengeAvailable(available)
        : available < size
        ? '${s.challengeAvailable(available)} · ${s.challengeWillHave(effective)}'
        : s.challengeWillHave(effective);
    final accent = subject == null ? fc.brand : fc.subject(subject!);
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('challenge-steps'),
            padding: const EdgeInsets.fromLTRB(
              KSpace.lg,
              0,
              KSpace.lg,
              KSpace.lg,
            ),
            children: [
              _StepTitle(n: 1, text: s.challengeStepSubject),
              _Chips(
                children: [
                  _Chip(
                    key: const ValueKey('subject-mixed'),
                    label: s.challengeMixed,
                    icon: Icons.shuffle_rounded,
                    accent: fc.brand,
                    selected: subject == null,
                    onTap: () => onSubject(null),
                  ),
                  for (final x in subjects)
                    _Chip(
                      key: ValueKey('subject-${x.name}'),
                      label: s.subjectName(x),
                      icon: x.icon,
                      accent: fc.subject(x),
                      selected: subject == x,
                      onTap: () => onSubject(x),
                    ),
                ],
              ),
              _StepTitle(n: 2, text: s.challengeStepTopics),
              if (subject == null)
                Text(s.challengeMixedNote, style: soft)
              else
                _Chips(
                  children: [
                    _Chip(
                      key: const ValueKey('topic-all'),
                      label: s.challengeAllTopics,
                      accent: accent,
                      selected: topics.isEmpty,
                      onTap: () => onTopic(null),
                    ),
                    for (final c in chapters)
                      _Chip(
                        key: ValueKey('topic-${c.number}'),
                        label: pickText(c.title, s.lang).isEmpty
                            ? '${c.number}'
                            : '${c.number}. ${pickText(c.title, s.lang)}',
                        accent: accent,
                        selected: topics.contains(c),
                        onTap: () => onTopic(c),
                      ),
                  ],
                ),
              _StepTitle(n: 3, text: s.challengeStepCount),
              // one list item: the words under the chips come and go with it
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Chips(
                    children: [
                      for (final n in sizes)
                        _Chip(
                          key: ValueKey('size-$n'),
                          label: '$n',
                          accent: accent,
                          selected: n == size,
                          minWidth: 56,
                          onTap: () => onSize(n),
                        ),
                    ],
                  ),
                  if (note != null)
                    Padding(
                      key: const ValueKey('challenge-note'),
                      padding: const EdgeInsets.only(top: KSpace.sm),
                      child: Text(note, style: soft),
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: KSpace.sm),
                      child: Text(error!, style: soft),
                    ),
                ],
              ),
            ],
          ),
        ),
        // always visible: the page's SafeArea keeps it above the system bars
        DecoratedBox(
          decoration: BoxDecoration(
            color: fc.bg,
            border: Border(top: BorderSide(color: fc.hairline)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: ResponsiveButtonWidth(
              child: Pressable(
                enabled: onStart != null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 52,
                  ),
                  child: FilledButton(
                    key: const ValueKey('challenge-play'),
                    onPressed: onStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
                      child: Text(s.playFirst, textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.n, required this.text});
  final int n;
  final String text;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.lg, bottom: KSpace.sm),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fc.tint(fc.brand, 0.16),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$n',
              textScaler: TextScaler.noScaling,
              style: FType.label.copyWith(color: fc.brandText),
            ),
          ),
          const SizedBox(width: KSpace.sm),
          Expanded(
            child: Text(text, style: FType.headline.copyWith(color: fc.text)),
          ),
        ],
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: KSpace.sm, runSpacing: KSpace.sm, children: children);
}

/// One choice: >= 48 dp, the press feel, selected = tinted + check.
class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.accent,
    required this.selected,
    required this.onTap,
    this.icon,
    this.minWidth = 48,
  });

  final String label;
  final IconData? icon;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final mark = selected ? Icons.check_rounded : icon;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: FMotion.fast,
          constraints: BoxConstraints(minHeight: 48, minWidth: minWidth),
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.md,
            vertical: KSpace.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? fc.tint(accent, 0.16) : fc.surface,
            borderRadius: BorderRadius.circular(KRadius.chip),
            border: Border.all(
              color: selected ? accent : fc.hairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (mark != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: KSpace.xs),
                  child: Icon(mark, size: 18, color: accent),
                ),
              Flexible(
                child: Text(
                  label,
                  style: (selected ? FType.bodyStrong : FType.body).copyWith(
                    color: fc.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.busy = false, this.action});
  final String text;
  final bool busy;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(KSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) const CircularProgressIndicator(),
          if (text.isNotEmpty) Text(text, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: KSpace.md),
            FilledButton(onPressed: action!.$2, child: Text(action!.$1)),
          ],
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------- share card

/// The card a student sends: title, subject, score, Fhemt - no wilaya, no
/// school. Drawn here and sent as a picture with the link.
class ChallengeCard extends StatelessWidget {
  const ChallengeCard({
    super.key,
    required this.challenge,
    required this.score,
  });
  final Challenge challenge;
  final int score;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final c = context.fc.subject(challenge.subject);
    return Container(
      width: 320,
      padding: const EdgeInsets.all(KSpace.xl),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [c, HSLColor.fromColor(c).withLightness(0.25).toColor()],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(challenge.subject.icon, color: FPalette.white, size: 40),
          const SizedBox(height: KSpace.sm),
          Text(
            s.challengeTitle(challenge.title),
            textAlign: TextAlign.center,
            style: FType.title.copyWith(color: FPalette.white),
          ),
          const SizedBox(height: KSpace.md),
          Text(
            '$score/${challenge.size}',
            style: FType.display.copyWith(color: FPalette.white, fontSize: 56),
          ),
          const SizedBox(height: KSpace.sm),
          Text(
            'فهمت · Fhemt',
            style: FType.label.copyWith(
              color: FPalette.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

class ChallengeShareView extends ConsumerStatefulWidget {
  const ChallengeShareView({
    super.key,
    required this.challenge,
    required this.score,
  });
  final Challenge challenge;
  final int score;

  @override
  ConsumerState<ChallengeShareView> createState() => _ChallengeShareViewState();
}

class _ChallengeShareViewState extends ConsumerState<ChallengeShareView> {
  final _card = GlobalKey();

  Future<void> _share() async {
    final s = FhemtStrings.of(context);
    final url = 'https://kampus-link.com/c/${widget.challenge.code}';
    final share = ref.read(challengeShareProvider); // before the awaits
    List<int>? png;
    try {
      final boundary =
          _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final image = await boundary?.toImage(pixelRatio: 3);
      final data = await image?.toByteData(format: ui.ImageByteFormat.png);
      png = data?.buffer.asUint8List();
    } catch (_) {}
    Analytics.log('challenge_shared');
    await share(
      '${s.challengeShareText(widget.score, widget.challenge.size)}\n$url',
      png,
    );
    // Notifications V2: after sending, the permission (to hear the result)
    if (mounted && ref.read(notifV2Provider)) {
      await askNotifAtMoment(context, ref, NotifAskReason.challenge);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    return ListView(
      padding: const EdgeInsets.all(KSpace.xl),
      children: [
        Center(
          child: RepaintBoundary(
            key: _card,
            child: ChallengeCard(
              challenge: widget.challenge,
              score: widget.score,
            ),
          ),
        ),
        const SizedBox(height: KSpace.lg),
        // 48 dp high: easy to long-press and copy
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: SelectableText(
              'kampus-link.com/c/${widget.challenge.code}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const SizedBox(height: KSpace.lg),
        FilledButton.icon(
          onPressed: _share,
          icon: const Icon(Icons.send_rounded),
          label: Text(s.sendChallenge),
        ),
        TextButton(
          onPressed: () => context.go('/home'),
          child: Text(s.backHome),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- a friend opens the link

class ChallengePlayPage extends ConsumerStatefulWidget {
  const ChallengePlayPage({super.key, required this.code});
  final String code;

  @override
  ConsumerState<ChallengePlayPage> createState() => _ChallengePlayPageState();
}

class _ChallengePlayPageState extends ConsumerState<ChallengePlayPage> {
  Challenge? _c;
  Object? _error;
  bool _playing = false;

  /// polish 11: the result right after playing gets the win moment once.
  bool _justPlayed = false;
  final _clock = Stopwatch();

  ChallengeRepository get _repo => ref.read(challengeRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _repo.flush(widget.code);
      final c = await _repo.open(widget.code);
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _done(
    Challenge c,
    List<GameQuestion> qs,
    List<int> answers,
  ) async {
    _clock.stop();
    final score = [
      for (var i = 0; i < answers.length && i < qs.length; i++)
        if (answers[i] == qs[i].correct) 1,
    ].length;
    inBackground(
      ref
          .read(coreLoopRepositoryProvider)
          .recordAnswers(qs, answers, source: BrainSource.challenge),
      'challenge answers',
    );
    unawaited(showBrainRecap(context, ref, [
      for (var i = 0; i < answers.length && i < qs.length; i++) (qs[i].questionId, answers[i] == qs[i].correct),
    ]));
    Analytics.log('challenge_played', {'score': score});
    unawaited(ref.read(unlockProvider.notifier).studied());
    try {
      final after = await _repo.score(c.code, score, _clock.elapsed.inSeconds);
      if (mounted) {
        setState(() {
          _c = after;
          _playing = false;
          _justPlayed = true;
        });
        if (after.won) unawaited(maybeAskReview(context, ref));
      }
    } catch (e) {
      // offline: the score waits on the phone and is sent next time
      if (mounted) {
        setState(() {
          _playing = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final c = _c;
    final Widget body;
    if (c == null) {
      body = _error == null
          // 5 s rule (ui/states.dart): then words + Try again
          ? LoadingView(onRetry: _load)
          : _Message(
              text: _err(s, _error!),
              action: (
                s.tryAgainError,
                () {
                  setState(() => _error = null);
                  _load();
                },
              ),
            );
    } else if (_playing) {
      final qs = c.questions(s.lang);
      body = QuizGameView(
        mode: GameMode.daily5,
        autoAdvance: false,
        questions: qs,
        onAnswers: (a, _) => _done(c, qs, a),
      );
    } else {
      final played = _justPlayed;
      _justPlayed = false;
      body = ChallengeResultView(
        winMoment: played,
        challenge: c,
        note: _error == null ? null : _err(s, _error!),
        onPlay: c.mine == null && !c.expired && c.questionsRaw.isNotEmpty
            ? () {
                _clock
                  ..reset()
                  ..start();
                setState(() {
                  _error = null;
                  _playing = true;
                });
              }
            : null,
        onRematch: () =>
            context.push('/challenge/new?subject=${c.subject.name}'),
      );
    }
    return FhemtFrame(
      phone: true,
      child: Scaffold(
        appBar: AppBar(title: Text(s.challengeFriend)),
        body: SafeArea(child: body),
      ),
    );
  }
}

/// Side by side: every real result (names + scores), mine marked. Before
/// playing: the creator's score and a Start button.
class ChallengeResultView extends StatelessWidget {
  const ChallengeResultView({
    super.key,
    required this.challenge,
    this.onPlay,
    this.onRematch,
    this.note,
    this.winMoment = false,
  });

  /// polish 11: win sound + confetti (just played).
  final bool winMoment;
  final Challenge challenge;
  final VoidCallback? onPlay;
  final VoidCallback? onRematch;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final fc = context.fc;
    final results = [...challenge.results]
      ..sort(
        (a, b) =>
            ((b['score'] as int?) ?? 0).compareTo((a['score'] as int?) ?? 0),
      );
    final list = _list(context, s, fc, results);
    if (!winMoment) return list;
    return Stack(children: [list, const WinMoment()]);
  }

  Widget _list(BuildContext context, FhemtStrings s, FhemtColors fc, List<Map<String, dynamic>> results) {
    return ListView(
      padding: const EdgeInsets.all(KSpace.xl),
      children: [
        Icon(
          challenge.subject.icon,
          size: 44,
          color: context.fc.subject(challenge.subject),
        ),
        const SizedBox(height: KSpace.sm),
        Text(
          s.challengeTitle(challenge.title),
          textAlign: TextAlign.center,
          style: FType.title.copyWith(color: fc.text),
        ),
        Text(
          s.questionsCount(challenge.size),
          textAlign: TextAlign.center,
          style: FType.body.copyWith(color: fc.textSoft),
        ),
        const SizedBox(height: KSpace.lg),
        for (final r in results)
          Container(
            margin: const EdgeInsets.only(bottom: KSpace.sm),
            padding: const EdgeInsets.all(KSpace.md),
            decoration: BoxDecoration(
              color: r['me'] == true ? fc.tint(fc.brand, 0.18) : fc.surface,
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_outline_rounded),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  // a username reads left to right, also in Arabic
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      '@${r['name']}',
                      textDirection: TextDirection.ltr,
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                  ),
                ),
                Text(
                  '${r['score']}/${challenge.size}',
                  style: FType.number(20, color: fc.text),
                ),
              ],
            ),
          ),
        if (challenge.mine != null && challenge.results.length == 1)
          Text(
            s.waitingFriend,
            textAlign: TextAlign.center,
            style: FType.body.copyWith(color: fc.textSoft),
          ),
        if (challenge.expired && challenge.mine == null)
          Text(
            s.challengeEnded,
            textAlign: TextAlign.center,
            style: FType.body.copyWith(color: fc.textSoft),
          ),
        if (note != null) ...[
          const SizedBox(height: KSpace.sm),
          Text(
            note!,
            textAlign: TextAlign.center,
            style: FType.body.copyWith(color: fc.textSoft),
          ),
        ],
        const SizedBox(height: KSpace.xl),
        if (onPlay != null)
          FilledButton(onPressed: onPlay, child: Text(s.start)),
        if (onPlay == null && onRematch != null)
          FilledButton.tonal(onPressed: onRematch, child: Text(s.rematch)),
        TextButton(
          onPressed: () => context.go('/home'),
          child: Text(s.backHome),
        ),
      ],
    );
  }
}
