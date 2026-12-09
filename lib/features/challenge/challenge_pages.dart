import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/catalog/catalog.dart' show catalogValueProvider;
import '../../data/challenge/challenge_repository.dart';
import '../../data/core_loop/core_loop_repository.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart' show pickText;
import '../../ui/fhemt/tokens.dart';
import '../../data/unlock/unlock_stages.dart';
import '../../ui/states.dart' show LoadingView;
import '../daily5/fhemt_frame.dart';
import 'challenge_share.dart';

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

/// «تحدَّ صديقًا»: pick a chapter (preselected from a lesson), 5 or 10
/// questions from its reviewed lessons on this phone, a preset title; play
/// first; then send the link. No free text anywhere.
class ChallengeCreatePage extends ConsumerStatefulWidget {
  const ChallengeCreatePage({super.key, this.subject, this.chapter});

  final String? subject;
  final int? chapter;

  @override
  ConsumerState<ChallengeCreatePage> createState() =>
      _ChallengeCreatePageState();
}

class _ChallengeCreatePageState extends ConsumerState<ChallengeCreatePage> {
  List<ChallengeChapter>? _chapters;
  ChallengeChapter? _chapter;
  int _size = 5;
  String _title = challengeTitles.first;
  List<PickedQuestion>? _picked;
  Challenge? _made;
  int _score = 0;
  bool _busy = false;
  String? _error;
  final _clock = Stopwatch();

  ChallengeRepository get _repo => ref.read(challengeRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ids = <int>[
      for (final m in ref.read(catalogValueProvider)?.modules ?? const []) m.id,
    ];
    final list = await _repo.chapters(ids);
    if (!mounted) return;
    setState(() {
      _chapters = list;
      _chapter = list
          .where(
            (c) =>
                c.subject.name == widget.subject && c.number == widget.chapter,
          )
          .firstOrNull;
    });
  }

  Future<void> _start() async {
    final c = _chapter;
    if (c == null) return;
    final lang = Localizations.localeOf(context).languageCode;
    final picked = await _repo.pick(c, _size, lang);
    if (!mounted) return;
    if (picked.length < _size) {
      setState(() => _error = FhemtStrings.of(context).challengeNoQuestions);
      return;
    }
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
    unawaited(
      ref.read(coreLoopRepositoryProvider).recordAnswers(games, answers),
    );
    await _send();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final c = await _repo.create(
        title: _title,
        subject: _chapter!.subject,
        chapter: _chapter!.number,
        picked: _picked!,
        score: _score,
        seconds: _clock.elapsed.inSeconds,
      );
      Analytics.log('challenge_created', {'size': _size});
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
    } else {
      body = _Setup(
        chapters: _chapters,
        chapter: _chapter,
        size: _size,
        title: _title,
        error: _error,
        onChapter: (c) => setState(() => _chapter = c),
        onSize: (n) => setState(() => _size = n),
        onTitle: (t) => setState(() => _title = t),
        onStart: _chapter == null ? null : _start,
      );
    }
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(s.challengeFriend)),
        body: SafeArea(child: body),
      ),
    );
  }
}

class _Setup extends StatelessWidget {
  const _Setup({
    required this.chapters,
    required this.chapter,
    required this.size,
    required this.title,
    required this.error,
    required this.onChapter,
    required this.onSize,
    required this.onTitle,
    required this.onStart,
  });

  final List<ChallengeChapter>? chapters;
  final ChallengeChapter? chapter;
  final int size;
  final String title;
  final String? error;
  final ValueChanged<ChallengeChapter> onChapter;
  final ValueChanged<int> onSize;
  final ValueChanged<String> onTitle;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final fc = context.fc;
    final list = chapters;
    if (list == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(KSpace.lg),
      children: [
        Text(s.pickChapter, style: FType.headline.copyWith(color: fc.text)),
        const SizedBox(height: KSpace.sm),
        if (list.isEmpty)
          Text(
            s.challengeNoQuestions,
            style: FType.body.copyWith(color: fc.textSoft),
          ),
        for (final c in list)
          ListTile(
            selected: identical(c, chapter),
            onTap: () => onChapter(c),
            leading: Icon(c.subject.icon, color: context.fc.subject(c.subject)),
            trailing: identical(c, chapter)
                ? Icon(Icons.check_circle_rounded, color: fc.brand)
                : null,
            title: Text(
              pickText(c.title, s.lang).isEmpty
                  ? '${c.number}'
                  : '${c.number}. ${pickText(c.title, s.lang)}',
              style: FType.body.copyWith(color: fc.text),
            ),
          ),
        const SizedBox(height: KSpace.lg),
        SegmentedButton<int>(
          segments: [
            ButtonSegment(value: 5, label: Text(s.questionsCount(5))),
            ButtonSegment(value: 10, label: Text(s.questionsCount(10))),
          ],
          selected: {size},
          onSelectionChanged: (v) => onSize(v.first),
        ),
        const SizedBox(height: KSpace.lg),
        Wrap(
          spacing: KSpace.sm,
          runSpacing: KSpace.sm,
          children: [
            for (final t in challengeTitles)
              ChoiceChip(
                label: Text(s.challengeTitle(t)),
                selected: t == title,
                onSelected: (_) => onTitle(t),
              ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: KSpace.md),
          Text(error!, style: FType.body.copyWith(color: fc.textSoft)),
        ],
        const SizedBox(height: KSpace.xl),
        FilledButton(onPressed: onStart, child: Text(s.playFirst)),
      ],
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
    unawaited(ref.read(coreLoopRepositoryProvider).recordAnswers(qs, answers));
    Analytics.log('challenge_played', {'score': score});
    unawaited(ref.read(unlockProvider.notifier).studied());
    try {
      final after = await _repo.score(c.code, score, _clock.elapsed.inSeconds);
      if (mounted) {
        setState(() {
          _c = after;
          _playing = false;
        });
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
      body = ChallengeResultView(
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
  });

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
    return ListView(
      padding: const EdgeInsets.all(KSpace.xl),
      children: [
        Icon(challenge.subject.icon, size: 44, color: context.fc.subject(challenge.subject)),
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
