import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/background.dart';

import '../../brain/plan_core.dart' show questionP;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_plan_data.dart' show itemNumber;
import '../../data/brain/brain_plan_service.dart' show brainPlanServiceProvider;
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/brain/brain_service.dart' show BrainAnswer, BrainSource;
import '../../data/content/content_source.dart' show cdnBaseUrl;
import '../../data/learning/learning_providers.dart' show optionSeedProvider, quizRepositoryProvider;
import '../../data/learning/quiz_repository.dart' show QuizQuestion;
import '../../data/lessons/lesson_content.dart' show lessonHeadline;
import '../../data/providers.dart' show appDatabaseProvider, outboxRepositoryProvider;
import '../../data/video/video_models.dart';
import '../../data/video/video_providers.dart';
import '../../ui/fhemt/tokens.dart';
import '../home/quick_question_card.dart';
import '../profile/profile_button.dart';
import '../reels/reels_page.dart';
import 'video_feed.dart';
import 'video_strings.dart';

/// The Reels tab: the student's videos when there are any (switch on +
/// a catalog for their stream), else the swipe cards exactly as before.
class ReelsTabPage extends ConsumerWidget {
  const ReelsTabPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(videoLibraryNowProvider).isEmpty) return const ReelsPage(asTab: true);
    final feed = ref.watch(videoFeedProvider);
    final list = feed.value;
    if (list == null || list.isEmpty) {
      return feed.isLoading ? const Center(child: CircularProgressIndicator()) : const ReelsPage(asTab: true);
    }
    final s = VideoStrings.of(context);
    return Scaffold(
      body: VideoFeedView(
        key: ValueKey('video-tab-${list.length}-${list.first.id}'),
        videos: list,
        source: VideoSource.reels,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ProfileAvatarButton(dense: true),
            const SizedBox(width: KSpace.xs),
            // the swipe cards are still one tap away (full-screen /reels)
            ActionChip(
              key: const ValueKey('video-cards-chip'),
              avatar: const Icon(Icons.style_rounded, size: 18),
              label: Text(s.cards),
              onPressed: () => context.push('/reels'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One video full screen (chapter, Home card, "Watch why").
class VideoSinglePage extends ConsumerWidget {
  const VideoSinglePage({super.key, required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(videoLibraryNowProvider).byId(videoId);
    final close = IconButton(
      key: const ValueKey('video-close'),
      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      icon: const Icon(Icons.close_rounded, color: FPalette.white),
      onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
    );
    return Scaffold(
      backgroundColor: FhemtColors.dark.bg,
      body: v == null
          ? SafeArea(child: Align(alignment: AlignmentDirectional.topStart, child: close))
          : VideoFeedView(videos: [v], source: VideoSource.free, leading: close, endPage: false),
    );
  }
}

// ---------------------------------------------------------------- small entry points

String _cdn(String path) => '$cdnBaseUrl$path';

class _VideoTile extends StatelessWidget {
  const _VideoTile({super.key, required this.video, required this.label, required this.height});

  final VideoItem video;
  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final lang = VideoStrings.of(context).lang;
    final fc = context.fc;
    return Material(
      color: fc.surfaceRaised,
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/video/${Uri.encodeComponent(video.id)}'),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (video.poster != null)
                Image.network(
                  _cdn(video.poster!),
                  fit: BoxFit.cover,
                  cacheWidth: 480,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [FPalette.clear, FPalette.scrim80],
                  ),
                ),
              ),
              const Center(child: Icon(Icons.play_circle_fill_rounded, size: 56, color: FPalette.white)),
              PositionedDirectional(
                start: KSpace.md,
                end: KSpace.md,
                bottom: KSpace.sm,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: FType.caption.copyWith(color: FPalette.white)),
                    Text(
                      video.titleIn(lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FType.bodyStrong.copyWith(color: FPalette.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Study: the chapter's video at the top of the chapter (nothing when none).
class ChapterVideoCard extends ConsumerWidget {
  const ChapterVideoCard({super.key, required this.moduleId, required this.chapter});

  final int moduleId;
  final int chapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(videoLibraryNowProvider).chapterVideo(moduleId, chapter);
    if (v == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.sm),
      child: _VideoTile(
        key: ValueKey('chapter-video-$moduleId-$chapter'),
        video: v,
        label: VideoStrings.of(context).chapterVideo,
        height: 120,
      ),
    );
  }
}

/// Home: one recommended video (hidden until the catalog has videos).
class HomeVideoCard extends ConsumerWidget {
  const HomeVideoCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(videoLibraryNowProvider).isEmpty) return const SizedBox.shrink();
    final list = ref.watch(videoFeedProvider).value ?? const <VideoItem>[];
    final v = list.where((v) => v.kind != VideoKind.mistake).firstOrNull;
    if (v == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.lg),
      child: _VideoTile(key: const ValueKey('home-video-card'), video: v, label: VideoStrings.of(context).forYou, height: 140),
    );
  }
}

/// After a wrong answer: "Watch why (30s)" when a mistake video exists for
/// that misconception (nothing otherwise).
class WatchWhyButton extends ConsumerWidget {
  const WatchWhyButton({super.key, required this.misconception, this.moduleId});

  final String misconception;
  final int? moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lib = ref.watch(videoLibraryNowProvider);
    final v = lib.mistakeVideo(misconception, moduleId: moduleId) ?? lib.mistakeVideo(misconception);
    if (v == null) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const ValueKey('video-watch-why'),
        onPressed: () => context.push('/video/${Uri.encodeComponent(v.id)}'),
        icon: const Icon(Icons.play_circle_outline_rounded),
        label: Text(VideoStrings.of(context).watchWhy),
      ),
    );
  }
}

// ---------------------------------------------------------------- Practice this

/// The question ids for "Practice this": 3-5 questions of the video's skill
/// (or its chapter), the ones the brain expects the student to get right about
/// 70 % of the time first (questionP with the student's skill ratings).
Future<List<int>> practiceQuestionIds(
  WidgetRef ref, {
  required int moduleId,
  String? skill,
  int? chapter,
}) async {
  final data = await ref.read(brainPlanServiceProvider).moduleData(moduleId);
  final states = await ref.read(brainProvider).skillStates(moduleId);
  Set<int>? chapterLessons;
  if (skill == null && chapter != null) {
    final db = ref.read(appDatabaseProvider);
    final rows = await (db.select(db.lessons)..where((t) => t.moduleId.equals(-moduleId))).get();
    chapterLessons = {for (final r in rows) if (lessonHeadline(r, 'ar').unitNumber == chapter) r.id};
  }
  final items = [
    for (final it in data.items)
      if (!it.isCard &&
          itemNumber(it.id) != null &&
          (skill != null ? it.skill == skill : (chapterLessons?.contains(data.lessonOf[it.id]) ?? false)))
        it,
  ];
  return pickPractice([for (final it in items) (id: itemNumber(it.id)!, p: questionP(it, states))]);
}

/// Closest to p = 0.7 first, at most 5 (pure: tested).
List<int> pickPractice(List<({int id, double p})> items, {int max = 5}) {
  final sorted = [...items]..sort((a, b) {
      final c = (a.p - 0.7).abs().compareTo((b.p - 0.7).abs());
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  return [for (final e in sorted.take(max)) e.id];
}

class VideoPracticePage extends ConsumerStatefulWidget {
  const VideoPracticePage({super.key, required this.moduleId, this.skill, this.chapter, this.videoId, this.idsOverride});

  final int moduleId;
  final String? skill;
  final int? chapter;
  final String? videoId;

  /// Tests: fixed question ids.
  final List<int>? idsOverride;

  @override
  ConsumerState<VideoPracticePage> createState() => _VideoPracticePageState();
}

class _VideoPracticePageState extends ConsumerState<VideoPracticePage> {
  List<int>? _ids;
  var _i = 0;
  var _right = 0;
  var _answered = 0;
  QuizQuestion? _q;
  bool? _correct;
  int? _chosen;
  final _clock = Stopwatch();
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await null; // the language is read after initState
    if (!mounted) return;
    List<int> ids;
    try {
      ids = widget.idsOverride ??
          await practiceQuestionIds(ref, moduleId: widget.moduleId, skill: widget.skill, chapter: widget.chapter);
    } catch (_) {
      ids = const [];
    }
    if (!mounted) return;
    _ids = ids;
    await _show();
  }

  Future<void> _show() async {
    final ids = _ids!;
    _q = null;
    _correct = null;
    _chosen = null;
    while (_i < ids.length) {
      final lang = VideoStrings.of(context).lang;
      final found = await ref.read(quizRepositoryProvider).questionById(ids[_i], lang);
      if (!mounted) return;
      if (found != null) {
        _q = found.question;
        break;
      }
      _i++; // not on this phone
    }
    _clock
      ..reset()
      ..start();
    if (mounted) setState(() {});
    if (_q == null) _finish();
  }

  void _answer(bool correct) {
    final q = _q!;
    _clock.stop();
    _answered++;
    if (correct) _right++;
    inBackground(ref.read(outboxRepositoryProvider).enqueue('answer', {
      'question_id': q.id,
      'choice': _chosen ?? -1,
      'at': DateTime.now().toUtc().toIso8601String(),
    }), 'video answer');
    unawaited(ref.read(brainProvider).answer(BrainAnswer(
      correct: correct,
      source: BrainSource.free,
      questionId: q.id,
      moduleId: widget.moduleId,
      skillId: widget.skill,
      timeMs: _clock.elapsedMilliseconds,
    )));
    setState(() => _correct = correct);
  }

  void _next() {
    _i++;
    unawaited(_show());
  }

  void _finish() {
    if (_reported || _answered == 0) return;
    _reported = true;
    final v = widget.videoId == null ? null : ref.read(videoLibraryNowProvider).byId(widget.videoId!);
    if (v != null) unawaited(ref.read(videoHistoryProvider.notifier).practiced(v, _right, _answered));
  }

  @override
  void dispose() {
    _finish(); // left early: what was answered still counts
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = VideoStrings.of(context);
    final ids = _ids;
    final accent = context.fc.module(widget.moduleId);
    Widget body;
    if (ids == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (ids.isEmpty || (_q == null && _answered == 0)) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Text(s.noQuestions, key: const ValueKey('video-practice-none'), textAlign: TextAlign.center, style: FType.body),
        ),
      );
    } else if (_q == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.practiceResult(_right, _answered),
                  key: const ValueKey('video-practice-result'), textAlign: TextAlign.center, style: FType.headline),
              const SizedBox(height: KSpace.lg),
              FilledButton(
                key: const ValueKey('video-practice-done'),
                style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
                onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                child: Text(s.done),
              ),
            ],
          ),
        ),
      );
    } else {
      final q = _q!;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: QuickQuestionCard(
              key: ValueKey('video-q-${q.id}'),
              prompt: q.prompt,
              options: q.options,
              correctIndex: q.correctIndex,
              explanation: q.explanation,
              language: q.language,
              moduleName: '',
              accent: accent,
              figure: q.figure,
              optionFigures: q.optionFigures,
              questionId: q.id,
              shuffleSeed: ref.read(optionSeedProvider),
              onChosen: (i) => _chosen = i,
              onAnswered: _answer,
            ),
          ),
          if (_correct != null)
            Padding(
              padding: const EdgeInsets.all(KSpace.lg),
              child: FilledButton(
                key: const ValueKey('video-practice-next'),
                style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
                onPressed: _next,
                child: Text(s.next),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(ids == null || ids.isEmpty || _q == null ? s.practiceThis : s.questionOf(_i + 1, ids.length)),
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}
