import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/result.dart';
import '../../core/logging/logger.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../ui/fhemt/tokens.dart' show FhemtColors, FhemtThemeX;
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/content/content_v2_study.dart';
import '../../data/db/app_database.dart';
import '../../data/learning/learning_providers.dart';
import '../../data/learning/progress_repository.dart';
import '../../data/learning/quiz_repository.dart';
import '../../data/lessons/lesson_content.dart';
import '../../data/lessons/lesson_providers.dart';
import '../../data/lessons/lesson_repository.dart';
import '../../data/providers.dart';
import '../../data/sync/sync_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../render/lesson_view.dart';
import '../../render/reader_settings.dart';
import '../../ui/confetti.dart';
import '../../ui/download_issue.dart';
import '../../ui/states.dart';
import '../../render/math_text.dart';
import '../../core/config/phase2_flags.dart';
import '../../data/unlock/unlock_stages.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/play_strings.dart';
import '../../data/games/games_providers.dart' show lessonCardCountProvider;
import '../../data/reels/reels_source.dart' show ReelScope;
import '../../data/resume/resume_store.dart';
import '../cases/report_sheet.dart';
import '../challenge/challenge_pages.dart' show challengeRouteFor;
import '../daily5/fhemt_frame.dart';
import '../games/games_pages.dart';
import '../../data/catalog/catalog.dart' show isBacProvider;
import '../../ui/fhemt/games/episode_widgets.dart' show TestYourselfButton;
import '../../ui/responsive.dart';
import '../home/study_activity.dart';
import '../../data/clips/clip_counts.dart';
import '../../data/clips/clip_providers.dart';
import '../../data/clips/lesson_clips.dart';
import 'lesson_clip_view.dart';

/// The lesson reader: header, blocks, resume (MASTER_PLAN 7.7), text size,
/// lesson language, "Mark as done" -> next lesson. Works fully offline.
class LessonReaderPage extends ConsumerStatefulWidget {
  const LessonReaderPage({
    super.key,
    required this.moduleId,
    required this.lessonId,
  });

  final int moduleId;
  final int lessonId;

  @override
  ConsumerState<LessonReaderPage> createState() => _LessonReaderPageState();
}

class _LessonReaderPageState extends ConsumerState<LessonReaderPage> {
  final _view = GlobalKey<LessonViewState>();
  late final LessonRepository _lessons;
  late final ProgressRepository _progress;
  late final QuizRepository _quiz;
  late final AppLifecycleListener _life;
  late final ClipCounts _clipCounts;

  /// Lesson clips (switch lesson_clips), read before the lesson is drawn:
  /// nothing is added to an open lesson.
  ClipPlacements _placements = ClipPlacements.none;
  Timer? _debounce;

  bool _loading = true;
  LessonRow? _row;
  Map<String, dynamic>? _i18n;

  // B13 (A-06): the lesson is decoded once per (row, text, language), not at
  // every scroll stop.
  LessonContent? _memo;
  Object? _memoRow;
  Object? _memoI18n;
  String? _memoLang;

  LessonContent _contentFor(
    LessonRow row,
    Map<String, dynamic>? i18n,
    String lang,
  ) {
    final memo = _memo;
    if (memo != null &&
        identical(_memoRow, row) &&
        identical(_memoI18n, i18n) &&
        _memoLang == lang) {
      return memo;
    }
    _memoRow = row;
    _memoI18n = i18n;
    _memoLang = lang;
    return _memo = i18n == null
        ? LessonContent.of(row, lang)
        : LessonContent.fromI18n(row, i18n, lang);
  }

  LessonRow? _next;
  String? _resumeId;
  AppFailure? _failure;
  String? _contentLang;

  /// B13 (A-06): the block on screen changes at every scroll stop; only the
  /// "back to where you stopped" chip listens to it (no full rebuild).
  final _current = ValueNotifier<String?>(null);
  String? _pendingId;
  double _pendingProgress = 0;
  int _questions = 0;
  int _celebrations = 0;

  @override
  void initState() {
    super.initState();
    _lessons = ref.read(lessonRepositoryProvider);
    _progress = ref.read(progressRepositoryProvider);
    _quiz = ref.read(quizRepositoryProvider);
    _clipCounts = ref.read(clipCountsProvider);
    _life = AppLifecycleListener(onHide: _flush, onPause: _flush);
    _load();
  }

  /// A damaged or locked lesson on the phone: words + Try again, never an
  /// endless spinner.
  Future<void> _load() async {
    try {
      await _open();
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'open lesson ${widget.lessonId}');
      if (mounted) setState(() => _failure = UnknownFailure(error));
    }
  }

  void _retry() {
    setState(() => _failure = null);
    unawaited(_load());
  }

  Future<void> _open() async {
    final row = await _lessons.lesson(widget.lessonId);
    final position = await _lessons.readingPosition(widget.lessonId);
    final next = row == null ? null : await _lessons.nextLesson(row);
    final questions = await _quiz.questionCount(widget.lessonId);
    final i18n = row == null ? null : await decodeLessonI18n(row.i18nJson);
    final clips = mounted && ref.read(lessonClipsOnProvider) ? ref.read(lessonClipsProvider) : null;
    final placements = await clips?.saved() ?? ClipPlacements.none;
    if (!mounted) return;
    setState(() {
      _row = row;
      _i18n = i18n;
      _placements = placements;
      _next = next;
      _questions = questions;
      _resumeId = position?.blockId;
      _loading = false;
    });
    if (clips != null) unawaited(_refreshClips(clips));
    if (row != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _recordResume(row));
      // Brain V1: a lesson view (nothing at all while the brain is off)
      unawaited(
        ref
            .read(brainProvider)
            .view(lessonId: widget.lessonId, moduleId: row.moduleId),
      );
    }
  }

  ResumeItem _resumeItem(String title) => ResumeItem(
    kind: ResumeKind.lesson,
    moduleId: widget.moduleId,
    lessonId: widget.lessonId,
    title: title,
    at: DateTime.now(),
  );

  /// The resume bar: an opened lesson that is not done yet is «the last
  /// unfinished lesson» (title in the language the student reads).
  Future<void> _recordResume(LessonRow row) async {
    if (!mounted) return;
    final store = ref.read(resumeProvider.notifier);
    final lang = Localizations.localeOf(context).languageCode;
    final title = _contentFor(row, _i18n, _contentLang ?? lang).title;
    final done = await guard(() => ref.read(lessonDoneProvider(row.id).future));
    if (!mounted) return;
    if (done case Ok(value: false)) {
      await store.started(_resumeItem(title));
    } else if (done case Ok(value: true)) {
      await store.finished(_resumeItem(title));
    }
  }

  void _onPosition(String blockId, double progress) {
    _pendingId = blockId;
    _pendingProgress = progress;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), _flush);
    _current.value = blockId;
  }

  /// Saves the position now (debounce end, leaving, app in background).
  void _flush() {
    _debounce?.cancel();
    final id = _pendingId;
    if (id == null) return;
    _pendingId = null;
    unawaited(
      guard(
        () => _progress.saveReadingPosition(
          widget.lessonId,
          id,
          _pendingProgress,
        ),
      ),
    );
  }

  Future<void> _markDone(LessonRow row) async {
    final unlock = ref.read(unlockProvider.notifier); // before the await
    final resume = ref.read(resumeProvider.notifier);
    await guard(() => _progress.completeLesson(row.id));
    _clipCounts.finished(row.id);
    unawaited(resume.finished(_resumeItem(''))); // gone from the resume bar
    unawaited(unlock.studied()); // job 7
    if (mounted) setState(() => _celebrations++);
  }

  void _openQuiz() {
    _flush();
    context.go('/modules/${widget.moduleId}/lesson/${widget.lessonId}/quiz');
  }

  /// A language not stored yet is fetched for this lesson only (B6).
  Future<void> _pickLanguage(String code, List<String> available) async {
    if (available.contains(code)) {
      setState(() => _contentLang = code);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    messenger.showSnackBar(SnackBar(content: Text(l10n.langDownloading)));
    final failure = await ref
        .read(syncControllerProvider.notifier)
        .topUpLesson(widget.lessonId, code);
    if (!mounted) return;
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(downloadMessage(l10n, failure))),
      );
      return;
    }
    final row = await _lessons.lesson(widget.lessonId);
    final i18n = row == null ? null : await decodeLessonI18n(row.i18nJson);
    if (!mounted) return;
    setState(() {
      _row = row;
      _i18n = i18n;
      _contentLang = code;
    });
  }

  void _leave() {
    final next = _next;
    if (next != null) {
      context.go('/modules/${widget.moduleId}/lesson/${next.id}');
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/modules/${widget.moduleId}');
    }
  }

  @override
  void dispose() {
    _flush();
    _life.dispose();
    _current.dispose();
    super.dispose();
  }

  Widget? _clipsAfter(Map<String, List<ClipPlace>> clips, Object? blockId) {
    final here = clips['$blockId'];
    if (here == null) return null;
    final id = widget.lessonId;
    return Column(
      key: ValueKey('clips-$blockId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, p) in here.indexed) ...[
          if (i > 0) const SizedBox(height: KSpace.md),
          LessonClipView(
            key: ValueKey(p.clip.videoFile),
            clip: p.clip,
            onShown: () => _clipCounts.shown(id, p.clip.id, p.qRefs),
            onPlayed: () => _clipCounts.played(p.clip.id),
            onReplayed: () => _clipCounts.replayed(p.clip.id),
          ),
        ],
      ],
    );
  }

  /// The placement file again when it is old. The phone had none (the switch
  /// was just turned on): the clips come into THIS lesson, without opening it
  /// again. Otherwise the new file is for the next lesson: nothing moves.
  Future<void> _refreshClips(LessonClips clips) async {
    final missing = _placements.places.isEmpty;
    await clips.refresh();
    if (!missing || !mounted) return;
    final now = await clips.saved();
    if (mounted && now.places.isNotEmpty) setState(() => _placements = now);
  }

  String _languageName(AppLocalizations l10n, String code) => switch (code) {
    'ar' => l10n.languageNameAr,
    'fr' => l10n.languageNameFr,
    'en' => l10n.languageNameEn,
    _ => code,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final row = _row;
    final failure = _failure;
    if (failure != null && row == null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorView(failure: failure, onRetry: _retry),
      );
    }
    if (_loading) return const Scaffold(body: LoadingView());
    if (row == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyView(icon: Icons.search_off, title: l10n.lessonNotFound),
      );
    }
    final uiLang = Localizations.localeOf(context).languageCode;
    final content = _contentFor(row, _i18n, _contentLang ?? uiLang);
    final blocks = content.blocks;
    final clips = clipsOfLesson(_placements, content);
    final step = ref.watch(readerScaleStepProvider);
    // Content V2 (testers): a V2 lesson whose V1 lesson is done shows done
    final v2 = isV2LocalModule(row.moduleId);
    final done =
        switch (ref.watch(lessonDoneProvider(row.id))) {
          AsyncData(:final value) => value,
          _ => false,
        } ||
        (v2 &&
            (ref
                    .watch(v2CarriedDoneProvider((widget.moduleId, row.id)))
                    .value ??
                false));
    final accent = context.fc.module(widget.moduleId);
    final episode =
        ref.watch(phase2FlagsProvider).episodeCards && ref.watch(isBacProvider);
    final resumeIndex = _resumeId == null
        ? -1
        : blocks.indexWhere((b) => '${b['id']}' == _resumeId);

    return Scaffold(
      appBar: AppBar(
        title: MathText(
          content.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: l10n.reportMistake,
            icon: const Icon(Icons.flag_outlined),
            onPressed: () => showReportMistake(
              context,
              ref,
              targetType: 'lesson',
              targetId: '${widget.lessonId}',
              lessonId: widget.lessonId,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: l10n.lessonLanguage,
            icon: const Icon(Icons.translate_rounded),
            initialValue: content.language,
            onSelected: (code) => _pickLanguage(code, content.languages),
            itemBuilder: (_) => [
              for (final code in supportedLanguageCodes)
                PopupMenuItem(
                  value: code,
                  child: Text(
                    content.languages.contains(code)
                        ? _languageName(l10n, code)
                        : '${_languageName(l10n, code)}  \u2193',
                  ),
                ),
            ],
          ),
          PopupMenuButton<int>(
            tooltip: l10n.readerTextSize,
            icon: const Icon(Icons.format_size_rounded),
            initialValue: step,
            onSelected: (s) =>
                ref.read(readerScaleStepProvider.notifier).setStep(s),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('A-')),
              PopupMenuItem(value: 1, child: Text('A')),
              PopupMenuItem(value: 2, child: Text('A+')),
            ],
          ),
        ],
      ),
      body: Stack(
        children: [
          StudyActivity(
            child: LessonView(
              key: _view,
              blocks: blocks,
              language: content.language,
              scale: readerScale(step),
              initialBlockId: _resumeId,
              onPosition: _onPosition,
              // drawn after their block, never a block: positions, resume
              // and progress stay the lesson's own
              afterBlock: clips.isEmpty ? null : (_, i) => _clipsAfter(clips, blocks[i]['id']),
              onBlockLongPress: (blockId) => showReportMistake(
                context,
                ref,
                targetType: 'block',
                targetId: blockId,
                lessonId: widget.lessonId,
              ),
              header: episode
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Games C (switch p2_episode_cards)
                        // app UI: the app's direction, not the lesson's
                        Directionality(
                          textDirection: Directionality.of(context),
                          child: EpisodeTopCardFor(
                            moduleId: widget.moduleId,
                            lessonId: widget.lessonId,
                            // V2: the episode game pool is V1 (later)
                            questions: v2 ? 0 : _questions,
                          ),
                        ),
                        _LessonHeader(content: content, accent: accent),
                      ],
                    )
                  : _LessonHeader(content: content, accent: accent),
              footer: _LessonFooter(
                done: done,
                hasNext: _next != null,
                hasQuiz: _questions > 0,
                accent: accent,
                onDone: () => _markDone(row),
                onQuiz: _openQuiz,
                onNext: _leave,
                // job 6 (switch p2_challenge): challenge a friend on this chapter
                onChallenge:
                    ref.watch(phase2FlagsProvider).challenge &&
                        ref.watch(unlockProvider).has(3)
                    ? () => context.push(
                        challengeRouteFor(widget.moduleId, row.unitJson),
                      )
                    : null,
                // «Lock it in: 1 min of cards?» (this lesson's swipe cards)
                onLockIn:
                    (ref.watch(lessonCardCountProvider(row.id)).value ?? 0) >
                            0 ||
                        _questions > 0
                    ? () => context.push(
                        ReelScope(
                          moduleId: widget.moduleId,
                          lessons: [row.id],
                        ).route(),
                      )
                    : null,
                onTestYourself: episode && !v2 && _questions >= 3
                    ? () => startEpisodeGame(
                        context,
                        ref,
                        widget.moduleId,
                        widget.lessonId,
                      )
                    : null,
              ),
            ),
          ),
          if (_celebrations > 0)
            Positioned.fill(
              child: ConfettiBurst(key: ValueKey<int>(_celebrations)),
            ),
          ValueListenableBuilder<String?>(
            valueListenable: _current,
            builder: (context, shown, _) {
              final currentIndex = shown == null
                  ? resumeIndex
                  : blocks.indexWhere((b) => '${b['id']}' == shown);
              if (resumeIndex <= 1 || currentIndex >= resumeIndex - 1) {
                return const SizedBox.shrink();
              }
              return PositionedDirectional(
                start: 0,
                end: 0,
                bottom: KSpace.xl,
                child: Center(
                  child: ActionChip(
                    avatar: Icon(Icons.bookmark_rounded, color: accent),
                    label: Text(l10n.backToWhereYouStopped),
                    onPressed: () {
                      final id = _resumeId;
                      if (id != null) _view.currentState?.jumpToBlock(id);
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _LessonHeader extends StatelessWidget {
  const _LessonHeader({required this.content, required this.accent});

  final LessonContent content;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final n = content.unitNumber;
    final unit = [
      if (n != null) l10n.chapterLabel(n),
      if (content.unitTitle.isNotEmpty) content.unitTitle,
    ].join(' \u00b7 ');
    final minutes = content.row.estimatedMinutes;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (unit.isNotEmpty)
            MathText(
              unit.contains(r'\') ? unit : unit.toUpperCase(),
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
          const SizedBox(height: KSpace.xs),
          MathText(
            content.title,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (minutes != null) ...[
            const SizedBox(height: KSpace.sm),
            Row(
              children: [
                Icon(Icons.schedule_rounded, size: 16, color: kc.textSecondary),
                const SizedBox(width: KSpace.xs),
                Text(
                  l10n.minutesShort(minutes),
                  style: TextStyle(color: kc.textSecondary),
                ),
              ],
            ),
          ],
          const SizedBox(height: KSpace.md),
          Divider(color: kc.border, height: 1),
        ],
      ),
    );
  }
}

class _LessonFooter extends StatelessWidget {
  const _LessonFooter({
    required this.done,
    required this.hasNext,
    required this.hasQuiz,
    required this.accent,
    required this.onDone,
    required this.onQuiz,
    required this.onNext,
    this.onChallenge,
    this.onTestYourself,
    this.onLockIn,
  });

  final bool done;
  final bool hasNext;
  final bool hasQuiz;
  final Color accent;
  final VoidCallback onDone;
  final VoidCallback onQuiz;
  final VoidCallback onNext;
  final VoidCallback? onChallenge;

  /// Games C: «Test yourself now» (the episode game).
  final VoidCallback? onTestYourself;

  /// Home v2: «Lock it in: 1 min of cards?» once the lesson is done.
  final VoidCallback? onLockIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    // wide screens: the buttons at most 400 dp, centred (phones: unchanged)
    return ResponsiveButtonWidth(
      child: Padding(
      padding: const EdgeInsets.only(top: KSpace.xl),
      child: Column(
        children: [
          if (onTestYourself != null) ...[
            FhemtFrame(
              child: TestYourselfButton(accent: accent, onTap: onTestYourself!),
            ),
            const SizedBox(height: KSpace.md),
          ],
          if (!done && hasQuiz) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(accent),
                  foregroundColor: FhemtColors.onMain,
                  padding: const EdgeInsets.symmetric(vertical: KSpace.md),
                ),
                onPressed: onQuiz,
                icon: const Icon(Icons.quiz_rounded),
                label: Text(l10n.takeQuiz),
              ),
            ),
            const SizedBox(height: KSpace.sm),
            TextButton(onPressed: onDone, child: Text(l10n.markAsDone)),
          ] else if (!done)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(accent),
                  foregroundColor: FhemtColors.onMain,
                  padding: const EdgeInsets.symmetric(vertical: KSpace.md),
                ),
                onPressed: onDone,
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(l10n.markAsDone),
              ),
            )
          else ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle_rounded, color: kc.success),
                const SizedBox(width: KSpace.sm),
                Text(
                  l10n.lessonDone,
                  style: TextStyle(
                    color: kc.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: KSpace.md),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onNext,
                child: Text(hasNext ? l10n.nextLesson : l10n.backToModule),
              ),
            ),
            if (onLockIn != null)
              TextButton.icon(
                key: const ValueKey('lesson-lock-it-in'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onLockIn,
                icon: const Icon(Icons.style_rounded),
                label: Text(
                  PlayStrings.of(context).lockItIn,
                  textAlign: TextAlign.center,
                ),
              ),
            if (onChallenge != null)
              TextButton.icon(
                onPressed: onChallenge,
                icon: const Icon(Icons.sports_kabaddi_rounded),
                label: Text(FhemtStrings.of(context).challengeFriend),
              ),
          ],
        ],
      ),
      ),
    );
  }
}
