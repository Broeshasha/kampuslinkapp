import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connectivity/connectivity.dart';
import '../../core/errors/result.dart';
import '../../core/theme/tokens.dart';
import '../../data/learning/learning_providers.dart' show optionSeedProvider;
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/reels/reel_answers.dart';
import '../../data/resume/resume_store.dart';
import '../../data/reels/reels_source.dart';
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/report_button.dart';
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/skeleton.dart';
import '../../ui/fhemt/swipe.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart';
import '../cases/report_sheet.dart' show showReportMistake;
import '../daily5/fhemt_frame.dart';
import '../home/study_activity.dart';
import '../profile/profile_button.dart';
import 'reel_cards.dart';
import 'reels_checkpoint.dart';

/// Reels (Phase 2) before the videos exist: a vertical, full-screen pager
/// of real flash cards and lesson questions from the phone (works offline).
/// Answers are kept on the phone and sent like every other answer. Ends
/// honestly; never an empty screen. Home v2 (brief A): not a tab any more,
/// a full-screen page (/reels) opened for today's feed or for one subject /
/// chapter ([scope]), at card [start] (resume bar).
///
/// Nav V2 (founder 16 Dec): also the Reels TAB ([asTab]: today's feed, no
/// close button, the profile avatar at the top end). A pause every 30
/// cards (reels_checkpoint.dart) instead of the old hard stop at 30.
class ReelsPage extends ConsumerWidget {
  const ReelsPage({super.key, this.scope, this.start = 0, this.asTab = false});

  /// null = today's feed.
  final ReelScope? scope;
  final int start;

  /// The bottom-bar tab (no close button: the nav bar is the way out).
  final bool asTab;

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
          asTab: asTab,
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
      phone: true, // tablets / laptops: a phone-shaped centre
      child: Scaffold(
        body: Stack(
          children: [
            body,
            // full screen: one way out (48 dp), top start corner (the tab
            // has the nav bar instead)
            if (!asTab)
              PositionedDirectional(
                top: MediaQuery.paddingOf(context).top,
                start: 0,
                child: const _ReelsClose(),
              )
            // the tab with no cards yet: the avatar still opens the profile
            else if (async.value?.isEmpty ?? async.hasError)
              PositionedDirectional(
                top: MediaQuery.paddingOf(context).top + KSpace.xs,
                end: KSpace.xs,
                child: const ProfileAvatarButton(),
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
    this.asTab = false,
  });

  final List<Reel> reels;

  /// The Reels tab: no close button in the title bar, the avatar at the end.
  final bool asTab;

  /// First card shown (the resume bar brings the student back here).
  final int start;

  /// Kept as «the last unfinished cards session» until the honest end
  /// card is reached (null = not recorded, tests).
  final ResumeItem? resume;

  @override
  ConsumerState<ReelsPager> createState() => _ReelsPagerState();
}

class _ReelsPagerState extends ConsumerState<ReelsPager> {
  late final _page = PageController(initialPage: _start);
  late final int _start = widget.start.clamp(0, widget.reels.length - 1);

  /// The card under the finger (mid-swipe): only the «3/30» counter
  /// listens, the pager is not rebuilt (swipe kit, founder 9 Dec).
  late final _at = ValueNotifier<int>(_start);

  /// Checkpoints already offered in this session (reel index: 30, 60...).
  final _checkpoints = <int>{};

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
        (_) => unawaited(resume.started(r.copyWith(index: _start))),
      );
    }
  }

  /// After the swipe has settled (never in its frames): the resume bar.
  void _settled(int i) {
    _checkpoint(i);
    final r = widget.resume;
    if (r == null) return;
    final resume = ref.read(resumeProvider.notifier);
    // the honest end = the session is finished: gone from the resume bar
    unawaited(
      i >= widget.reels.length ? resume.finished(r) : resume.moved(r, i),
    );
  }

  /// Every 30 cards: «30 done! Quick 3-question quiz?» (once per mark;
  /// swiping back and forth does not bring it again).
  void _checkpoint(int i) {
    if (!isReelsCheckpoint(i, widget.reels.length)) return;
    if (!_checkpoints.add(i)) return;
    final from = i - reelsCheckpointEvery < 0 ? 0 : i - reelsCheckpointEvery;
    unawaited(
      showReelsCheckpoint(
        context,
        done: i,
        quiz: checkpointQuiz(widget.reels.sublist(from, i)),
        card: (context, r, onNext) =>
            _card(r, moduleAccent(r.moduleId), quiz: true, onNext: onNext),
      ),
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
    _at.dispose();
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
      _page.jumpToPage(_at.value + 1);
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

  /// [quiz] = the checkpoint's quick quiz: asked fresh (not shown as
  /// answered), the answer saved like any other.
  Widget _card(
    Reel r,
    Color accent, {
    bool quiz = false,
    VoidCallback? onNext,
  }) => switch (r) {
    FlashReel() => FlashReelCard(
      key: ValueKey('${quiz ? 'quiz-' : ''}${r.id}'),
      reel: r,
      accent: accent,
      saved: quiz ? null : _answers[r.id],
      onAnswer: (knewIt) => _answerCard(r, knewIt),
      onNext: onNext ?? _next,
    ),
    QuestionReel() => QuestionReelCard(
      key: ValueKey('${quiz ? 'quiz-' : ''}${r.id}'),
      reel: r,
      accent: accent,
      seed: ref.read(optionSeedProvider),
      saved: quiz ? null : _answers[r.id],
      onAnswer: (choice) => _answerQuestion(r, choice),
      onNext: onNext ?? _next,
    ),
    // The video player slots in here (never reached: the feed drops
    // videos while reelsVideosEnabled is false).
    VideoReel() => const SizedBox.shrink(),
  };

  /// Page [i] of the pager: a reel in its frame, or the honest end.
  Widget _reelPage(BuildContext context, int i, Map<int, String> names) {
    if (i == widget.reels.length) {
      return _ReelFrame(
        accent: context.fc.brand,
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
  }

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
          SwipePager(
            pageViewKey: const ValueKey('reels-pager'),
            label: 'reels',
            controller: _page,
            scrollDirection: Axis.vertical,
            itemCount: count,
            onPageChanged: (i) => _at.value = i,
            onSettled: _settled,
            itemBuilder: (context, i) => SwipeSlot(
              index: i,
              builder: (context) => _reelPage(context, i, names),
            ),
          ),
          // Title bar over the feed: name + offline note + position.
          PositionedDirectional(
            top: top + KSpace.sm,
            // after the close button (48 dp); the tab has none
            start: widget.asTab ? KSpace.lg : 48 + KSpace.xs,
            end: widget.asTab ? KSpace.xs : KSpace.lg,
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
                ValueListenableBuilder<int>(
                  valueListenable: _at,
                  builder: (context, at, _) => at < widget.reels.length
                      ? Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: KSpace.sm,
                          ),
                          child: Text(
                            '${at + 1}/${widget.reels.length}',
                            style: FType.number(13, color: fc.textSoft),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                // Nav V2: the profile from the Reels tab too
                if (widget.asTab) const ProfileAvatarButton(dense: true),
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
    final s = ShellStrings.of(context);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: FhemtEmptyState(
            art: EmptyArt.cards,
            title: s.reelsEmptyTitle,
            body: s.reelsEmptyBody,
            actionLabel: s.goStudy,
            actionIcon: Icons.menu_book_rounded,
            onAction: () => context.go('/modules'),
          ),
        ),
      ),
    );
  }
}
