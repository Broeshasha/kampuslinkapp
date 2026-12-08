import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connectivity/connectivity.dart';
import '../../core/errors/result.dart';
import '../../core/theme/tokens.dart';
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/reels/reel_answers.dart';
import '../../data/resume/resume_store.dart';
import '../../data/reels/reels_source.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/report_button.dart';
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/skeleton.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart';
import '../cases/report_sheet.dart' show showReportMistake;
import '../daily5/fhemt_frame.dart';
import '../home/study_activity.dart';
import 'reel_cards.dart';

/// Reels (Phase 2) before the videos exist: a vertical, full-screen pager
/// of real flash cards and lesson questions from the phone (works offline).
/// Answers are kept on the phone and sent like every other answer. Ends
/// honestly; never an empty screen. Home v2 (brief A): not a tab any more,
/// a full-screen page (/reels) opened for today's feed or for one subject /
/// chapter ([scope]), at card [start] (resume bar).
class ReelsPage extends ConsumerWidget {
  const ReelsPage({super.key, this.scope, this.start = 0});

  /// null = today's feed.
  final ReelScope? scope;
  final int start;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = Localizations.localeOf(context).languageCode;
    final scope = this.scope;
    final async = scope == null
        ? ref.watch(reelsProvider(lang))
        : ref.watch(scopedReelsProvider((lang, scope)));
    void retry() => scope == null
        ? ref.invalidate(reelsProvider(lang))
        : ref.invalidate(scopedReelsProvider((lang, scope)));
    final Widget body = switch (async) {
      AsyncValue(:final value?) when value.isNotEmpty => StudyActivity(
        child: ReelsPager(
          reels: value,
          start: start,
          resume: ResumeItem(
            kind: ResumeKind.cards,
            moduleId: scope?.moduleId ?? 0,
            lessons: scope?.lessons ?? const [],
            at: DateTime.now(),
          ),
        ),
      ),
      AsyncValue(:final value?) when value.isEmpty => const ReelsEmpty(),
      AsyncValue(hasError: true) => const ReelsEmpty(),
      _ => LoadingView(onRetry: retry),
    };
    return FhemtFrame(
      child: Scaffold(
        body: Stack(
          children: [
            body,
            // full screen now: one way out (48 dp), top start corner
            PositionedDirectional(
              top: MediaQuery.paddingOf(context).top,
              start: 0,
              child: const _ReelsClose(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReelsClose extends StatelessWidget {
  const _ReelsClose();

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('reels-close'),
    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: Icon(Icons.close_rounded, color: context.fc.text),
    onPressed: () {
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop();
      } else {
        GoRouter.maybeOf(context)?.go('/home');
      }
    },
  );
}

/// The pager itself (also used by tests with a fixed list).
class ReelsPager extends ConsumerStatefulWidget {
  const ReelsPager({
    super.key,
    required this.reels,
    this.start = 0,
    this.resume,
  });

  final List<Reel> reels;

  /// First card shown (the resume bar brings the student back here).
  final int start;

  /// Kept as «the last unfinished cards session» until the honest end
  /// card is reached (null = not recorded, tests).
  final ResumeItem? resume;

  @override
  ConsumerState<ReelsPager> createState() => _ReelsPagerState();
}

class _ReelsPagerState extends ConsumerState<ReelsPager> {
  late final _page = PageController(initialPage: _index);
  late int _index = widget.start.clamp(0, widget.reels.length - 1);

  /// reel id -> choice (question) / 1 knew it, 0 again (card). From the
  /// phone at start, then updated as the student answers.
  Map<String, int> _answers = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
    final r = widget.resume;
    if (r != null) {
      final resume = ref.read(resumeProvider.notifier);
      // after the first frame: providers are not changed while building
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(resume.started(r.copyWith(index: _index))),
      );
    }
  }

  void _moved(int i) {
    setState(() => _index = i);
    final r = widget.resume;
    if (r == null) return;
    final resume = ref.read(resumeProvider.notifier);
    // the honest end = the session is finished: gone from the resume bar
    unawaited(
      i >= widget.reels.length ? resume.finished(r) : resume.moved(r, i),
    );
  }

  Future<void> _loadSaved() async {
    final r = await guard(() => ref.read(reelAnswersProvider).saved());
    if (!mounted) return;
    if (r case Ok(:final value)) setState(() => _answers = value);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _remember(String id, int v) =>
      setState(() => _answers = {..._answers, id: v});

  Future<void> _answerQuestion(QuestionReel q, int choice) async {
    _remember(q.id, choice);
    await guard(() => ref.read(reelAnswersProvider).answerQuestion(q, choice));
  }

  Future<void> _answerCard(FlashReel c, bool knewIt) async {
    _remember(c.id, knewIt ? 1 : 0);
    await guard(
      () => ref.read(reelAnswersProvider).reviewCard(c, knewIt: knewIt),
    );
  }

  void _report(Reel r) {
    final (type, id) = switch (r) {
      FlashReel(:final cardId) => ('card', '$cardId'),
      QuestionReel(:final questionId) => ('question', '$questionId'),
      VideoReel(:final videoId) => ('video', videoId),
    };
    showReportMistake(
      context,
      ref,
      targetType: type,
      targetId: id,
      lessonId: r.lessonId,
    );
  }

  void _next() {
    final look = FhemtLook.of(context);
    if (look.animate && !look.lite) {
      _page.nextPage(duration: FMotion.slow, curve: FMotion.curveIn);
    } else {
      _page.jumpToPage(_index + 1);
    }
  }

  void _toTop() {
    final look = FhemtLook.of(context);
    if (look.animate && !look.lite) {
      _page.animateToPage(0, duration: FMotion.slow, curve: FMotion.curveIn);
    } else {
      _page.jumpToPage(0);
    }
  }

  Widget _card(Reel r, Color accent) => switch (r) {
    FlashReel() => FlashReelCard(
      key: ValueKey(r.id),
      reel: r,
      accent: accent,
      saved: _answers[r.id],
      onAnswer: (knewIt) => _answerCard(r, knewIt),
      onNext: _next,
    ),
    QuestionReel() => QuestionReelCard(
      key: ValueKey(r.id),
      reel: r,
      accent: accent,
      saved: _answers[r.id],
      onAnswer: (choice) => _answerQuestion(r, choice),
      onNext: _next,
    ),
    // The video player slots in here (never reached: the feed drops
    // videos while reelsVideosEnabled is false).
    VideoReel() => const SizedBox.shrink(),
  };

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final online = ref.watch(isOnlineProvider);
    final names = <int, String>{
      for (final m in ref.watch(visibleModulesProvider).value ?? const [])
        m.id: m.name,
    };
    final count = widget.reels.length + 1; // + the honest end
    return ColoredBox(
      color: fc.bg,
      child: Stack(
        children: [
          PageView.builder(
            key: const ValueKey('reels-pager'),
            controller: _page,
            scrollDirection: Axis.vertical,
            itemCount: count,
            onPageChanged: _moved,
            itemBuilder: (context, i) {
              if (i == widget.reels.length) {
                return _ReelFrame(
                  accent: fc.brand,
                  child: ReelsEndCard(
                    key: const ValueKey('reels-end'),
                    onStudy: () => context.go('/modules'),
                    onRestart: widget.reels.length > 1 ? _toTop : null,
                  ),
                );
              }
              final r = widget.reels[i];
              final subject = subjectForModule(r.moduleId);
              final accent = moduleAccent(r.moduleId);
              return _ReelFrame(
                accent: accent,
                icon: subject.icon,
                title: names[r.moduleId],
                onReport: () => _report(r),
                hint: i == 0,
                child: _card(r, accent),
              );
            },
          ),
          // Title bar over the feed: name + offline note + position.
          PositionedDirectional(
            top: top + KSpace.sm,
            // after the close button (48 dp)
            start: 48 + KSpace.xs,
            end: KSpace.lg,
            child: Row(
              children: [
                Text(s.tabReels, style: FType.title.copyWith(color: fc.text)),
                const SizedBox(width: KSpace.sm),
                if (!online)
                  Flexible(
                    child: StateNote(
                      kind: StateNoteKind.offline,
                      text: s.offlineSaved,
                    ),
                  )
                else
                  const Spacer(),
                if (_index < widget.reels.length) ...[
                  const SizedBox(width: KSpace.sm),
                  Text(
                    '${_index + 1}/${widget.reels.length}',
                    style: FType.number(13, color: fc.textSoft),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One full-screen page: the subject's colour wash, a small header (subject
/// + «report a mistake»), the card, and on the first page the swipe hint.
class _ReelFrame extends StatelessWidget {
  const _ReelFrame({
    required this.accent,
    required this.child,
    this.icon,
    this.title,
    this.onReport,
    this.hint = false,
  });

  final Color accent;
  final Widget child;
  final IconData? icon;
  final String? title;
  final VoidCallback? onReport;
  final bool hint;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return AccentWash(
      accent: accent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(KSpace.lg, top + 52, KSpace.lg, KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: fc.readable(accent)),
                    const SizedBox(width: KSpace.xs + 2),
                  ],
                  Expanded(
                    child: Text(
                      title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FType.label.copyWith(color: fc.readable(accent)),
                    ),
                  ),
                  if (onReport != null)
                    // the app's one «⋯ → Report a mistake» entry
                    KeyedSubtree(
                      key: const ValueKey('reel-report'),
                      child: ReportMistakeButton(onReport: onReport!),
                    ),
                ],
              ),
            ),
            const SizedBox(height: KSpace.xs),
            Expanded(child: child),
            SizedBox(
              height: 36,
              child: hint
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: fc.textSoft,
                        ),
                        Flexible(
                          child: Text(
                            s.swipeUp,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FType.caption.copyWith(color: fc.textSoft),
                          ),
                        ),
                      ],
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Nothing on the phone yet (new student, nothing downloaded): one calm
/// card that leads to Study.
class ReelsEmpty extends StatelessWidget {
  const ReelsEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = ShellStrings.of(context);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(KSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fc.tint(fc.brand, 0.2),
                ),
                child: Icon(
                  Icons.video_library_outlined,
                  size: 44,
                  color: fc.readable(fc.brand),
                ),
              ),
              const SizedBox(height: KSpace.lg),
              Text(
                s.reelsEmptyTitle,
                textAlign: TextAlign.center,
                style: FType.title.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.sm),
              Text(
                s.reelsEmptyBody,
                textAlign: TextAlign.center,
                style: FType.body.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.xl),
              FilledButton.icon(
                onPressed: () => context.go('/modules'),
                icon: const Icon(Icons.menu_book_rounded),
                label: Text(s.goStudy),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
