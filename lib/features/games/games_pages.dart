import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;

import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../core/connectivity/connectivity.dart';
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/brain/brain_service.dart';
import '../../data/brain/brain_plan_service.dart' show brainGameOrderProvider;
import '../../data/games/game_bot.dart';
import '../../data/games/game_progress.dart';
import '../../data/games/game_session.dart';
import '../../data/games/game_timers.dart';
import '../../data/games/games_providers.dart';
import '../../data/games/play_question.dart';
import '../../data/games/world_builder.dart';
import '../../data/sync/sync_controller.dart' show syncControllerProvider;
import '../../data/reels/reels_source.dart' show ReelScope;
import '../../data/resume/resume_store.dart';
import '../../ui/fhemt/nav_bar.dart' show NavSubjectScope;
import '../../ui/fhemt/events.dart';
import '../../ui/fhemt/games/episode_widgets.dart';
import '../../ui/fhemt/games/level_game_view.dart';
import '../../ui/fhemt/games/level_sheets.dart';
import '../../ui/fhemt/games/world_map_view.dart';
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/games_strings.dart';
import '../../ui/fhemt/skeleton.dart' show SkeletonBlock, SkeletonShimmer;
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart';
import '../cases/report_sheet.dart' show reportPlayedItem, showReportMistake;
import '../daily5/fhemt_frame.dart';
import '../home/study_activity.dart';
import '../../ui/responsive.dart';

/// Language of the game texts: bac content is ar + en; the phone picks
/// the UI language when the item has it, else Arabic (pickLanguage).
String gameLang(BuildContext context) => Localizations.localeOf(context).languageCode;

/// Islamic studies and history (martyrs): the bot never jokes there.
bool respectfulSubject(FSubject s) => s == FSubject.islamic || s == FSubject.historyGeo;

List<MapWorld> mapWorlds(GameModule m, GameProgress p) => [
  for (var i = 0; i < m.worlds.length; i++)
    MapWorld(
      world: m.worlds[i],
      unlocked: m.unlocked(i, p),
      records: p.world(m.moduleId, m.worlds[i].chapterRef),
    ),
];

/// Study -> subject -> «Play» (switch p2_world_map).
class GamesPlayTab extends ConsumerWidget {
  const GamesPlayTab({super.key, required this.moduleId});

  final int moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = GamesStrings.of(context);
    final lang = gameLang(context);
    ref.watch(gameProgressTickProvider);
    final flags = ref.watch(phase2FlagsProvider);
    final progress = ref.watch(gameProgressProvider);
    final subject = subjectForModule(moduleId);
    final async = ref.watch(gameModuleProvider((moduleId, lang)));
    // Brain V1 stage 2: the level order inputs, ready before a level starts
    ref.watch(brainGameOrderProvider(moduleId));
    void retry() {
      ref.read(duelPoolStoreProvider).forgetFailure(moduleId);
      ref.invalidate(gameModuleProvider((moduleId, lang)));
    }

    // back online: game files that failed are tried again at once
    ref.listen<bool>(isOnlineProvider, (was, now) {
      final why = ref.read(gameModuleProvider((moduleId, lang))).value?.emptyReason;
      if (now && was == false && (why == GamesEmpty.offline || why == GamesEmpty.poolsFailed)) retry();
    });
    // built before app_open said where the published files are (a subject
    // published since, like Arabic 3008 on 5 Dec): build it again now
    if (async.value case final v? when v.isEmpty && !v.pathKnown) {
      if (ref.read(duelPoolStoreProvider).hasPath(moduleId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) ref.invalidate(gameModuleProvider((moduleId, lang)));
        });
      }
    }
    return FhemtFrame(
      child: Material(
        type: MaterialType.transparency,
        child: switch (async) {
          // a reload (new pools in the background) keeps the map on screen
          AsyncValue(:final value?) when !value.isEmpty => WorldMapView(
            subject: subject,
            modesOn: flags.gameModes,
            worlds: mapWorlds(value, progress),
            onPlay: (w, n) => startLevel(context, ref, value, w, n),
          ),
          // 9 Dec (games audit E): say WHY there are no worlds; «coming
          // soon» only when there really are no game questions (or the
          // subject is not published)
          AsyncValue(:final value?) => switch (value.emptyReason) {
            GamesEmpty.lessonsDownloading => GamesDownloading(
              moduleId: moduleId,
              text: g.lessonsDownloading,
              progress: ref.watch(syncControllerProvider.select((s) => s.progress[moduleId])),
            ),
            GamesEmpty.poolsDownloading => GamesDownloading(moduleId: moduleId, text: g.gamesPreparing),
            GamesEmpty.noLessons => GamesNote(
              text: g.needLessons,
              onRetry: () {
                unawaited(ref.read(syncControllerProvider.notifier).downloadModule(moduleId));
                retry();
              },
            ),
            GamesEmpty.offline => GamesNote(text: g.needOnline, onRetry: retry, offline: true),
            GamesEmpty.poolsFailed => GamesNote(
              key: const ValueKey('games-failed'),
              text: g.gamesFailed,
              onRetry: retry,
            ),
            GamesEmpty.noGameQuestions || GamesEmpty.notPublished || GamesEmpty.none => GamesComingSoon(
              moduleId: moduleId,
            ),
          },
          // also an error Riverpod is still retrying (AsyncLoading + error):
          // say so at once instead of spinning
          AsyncValue(hasError: true) => GamesNote(text: g.needOnline, onRetry: retry, offline: true),
          // the map's shape while it loads (no spinner); nothing waits for
          // more than 5 s (founder, build 15)
          _ => SlowGuard(onRetry: retry, child: const MapSkeleton()),
        },
      ),
    );
  }
}

/// The subject's lessons (or its game files) are downloading: a calm
/// line with the progress when it is known. The worlds come by themselves
/// when the download ends (no Retry needed, no spinner forever).
class GamesDownloading extends StatelessWidget {
  const GamesDownloading({super.key, required this.moduleId, required this.text, this.progress});

  final int moduleId;
  final String text;
  final ({int done, int total})? progress;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final subject = subjectForModule(moduleId);
    final p = progress;
    final known = p != null && p.total > 0;
    return Center(
      key: const ValueKey('games-downloading'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: fc.subjectTint(subject), shape: BoxShape.circle),
              child: Icon(Icons.downloading_rounded, size: 44, color: fc.subject(subject)),
            ),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center, style: FType.bodyStrong.copyWith(color: fc.text)),
            const SizedBox(height: 16),
            SizedBox(
              width: 220,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: known ? (p.done / p.total).clamp(0.0, 1.0) : null,
                  minHeight: 6,
                  color: fc.subject(subject),
                  backgroundColor: fc.subjectTint(subject),
                ),
              ),
            ),
            if (known) ...[
              const SizedBox(height: 8),
              Text(g.lessonsProgress(p.done, p.total), style: FType.label.copyWith(color: fc.textSoft)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A subject whose games are not ready: says so + «Notify me» (kept on
/// the phone and logged; no new backend). Never an endless spinner.
class GamesComingSoon extends ConsumerStatefulWidget {
  const GamesComingSoon({super.key, required this.moduleId});

  final int moduleId;

  @override
  ConsumerState<GamesComingSoon> createState() => _GamesComingSoonState();
}

class _GamesComingSoonState extends ConsumerState<GamesComingSoon> {
  String get _key => 'games_notify_${widget.moduleId}';

  Future<void> _notify() async {
    await ref.read(sharedPrefsProvider).setBool(_key, true);
    Analytics.log('games_notify_me', {'module': widget.moduleId});
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = ShellStrings.of(context);
    final asked = ref.watch(sharedPrefsProvider).getBool(_key) ?? false;
    final subject = subjectForModule(widget.moduleId);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // generous empty state: the subject's colour, one line, one action
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: fc.subjectTint(subject), shape: BoxShape.circle),
              child: Icon(Icons.sports_esports_rounded, size: 44, color: fc.subject(subject)),
            ),
            const SizedBox(height: 16),
            Text(s.gamesSoon, textAlign: TextAlign.center, style: FType.bodyStrong.copyWith(color: fc.text)),
            const SizedBox(height: 16),
            if (asked)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle_rounded, color: fc.success, size: 20),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(s.notifyDone, style: FType.label.copyWith(color: fc.textSoft)),
                  ),
                ],
              )
            else
              FilledButton.tonalIcon(
                onPressed: _notify,
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(s.notifyMe),
              ),
            // never stuck on «coming soon» for the whole session once the
            // subject is published
            TextButton(
              key: const ValueKey('games-soon-retry'),
              onPressed: () {
                ref.read(duelPoolStoreProvider).forgetFailure(widget.moduleId);
                ref.invalidate(gameModuleProvider((widget.moduleId, gameLang(context))));
              },
              child: Text(GamesStrings.of(context).retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// One calm line + «Retry» (no lessons yet, offline, game files failed):
/// the app's one empty / error state.
class GamesNote extends StatelessWidget {
  const GamesNote({super.key, required this.text, required this.onRetry, this.offline = false});
  final String text;
  final VoidCallback onRetry;
  final bool offline;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: FhemtEmptyState(
        art: offline ? EmptyArt.offline : EmptyArt.games,
        title: text,
        actionLabel: GamesStrings.of(context).retry,
        actionIcon: Icons.refresh_rounded,
        onAction: onRetry,
      ),
    ),
  );
}

/// The world map loading: its banner and a few level circles, one shimmer.
class MapSkeleton extends StatelessWidget {
  const MapSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    key: const ValueKey('map-skeleton'),
    child: LayoutBuilder(
      builder: (context, box) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          const SkeletonBlock(height: 88, radius: KRadius.card),
          for (var i = 0; i < 5; i++)
            Padding(
              padding: EdgeInsetsDirectional.only(
                top: KSpace.xl,
                start: (box.maxWidth - 2 * KSpace.lg - 64) * (0.5 + 0.3 * math.sin(i * 1.15)),
              ),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonBlock(width: 64, height: 64, radius: 32),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Full page map (from the Home «Continue» card).
class GamesMapPage extends StatelessWidget {
  const GamesMapPage({super.key, required this.moduleId, this.title = ''});

  final int moduleId;
  final String title;

  @override
  Widget build(BuildContext context) => FhemtFrame(
    child: Scaffold(
      appBar: AppBar(title: Text(title.isEmpty ? GamesStrings.of(context).tabPlay : title)),
      body: GamesPlayTab(moduleId: moduleId),
    ),
  );
}

/// Map level tapped: the start sheet, then the game. "Next level" and
/// "Play again" come back here.
Future<void> startLevel(BuildContext context, WidgetRef ref, GameModule module, int worldIndex, int n) async {
  final world = module.worlds[worldIndex];
  final spec = world.levels[n - 1];
  final flags = ref.read(phase2FlagsProvider);
  final progress = ref.read(gameProgressProvider);
  final g = GamesStrings.of(context);
  final mode = playedMode(spec.mode, modesOn: flags.gameModes);
  final lengths = !flags.gameModes || mode == LevelMode.timeAttack
      ? const [GameLength.normal]
      : [
          GameLength.quick,
          GameLength.normal,
          GameLength.long,
          if (spec.bacItems >= bossMin) GameLength.bacExercise,
        ];
  final initial = mode == LevelMode.boss && lengths.contains(GameLength.bacExercise)
      ? GameLength.bacExercise
      : mode == LevelMode.breather && lengths.contains(GameLength.quick)
      ? GameLength.quick
      : GameLength.normal;
  final subject = subjectForModule(module.moduleId);
  final accent = context.fc.chapter(subject, world.number - 1);
  final choice = await showFSheet<LevelChoice>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (sheet) => FhemtFrame(
      child: LevelStartSheet(
        title: '${g.worldLevel(world.number, n)}${world.title.isEmpty ? '' : ' · ${world.title}'}',
        mode: mode,
        lengths: lengths,
        initialLength: initial,
        accent: accent,
        suggestedBot: GameBot.suggest(studentAccuracy: progress.accuracy, recentWins: progress.recentWins),
        showPersonality: flags.botPersonality,
        showNoTimer: flags.smartTimers && mode != LevelMode.speedTf && mode != LevelMode.timeAttack,
        quietBot: progress.quietBot,
        noTimer: progress.noTimer,
        onPlay: (c) => Navigator.of(sheet).pop(c),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (flags.botPersonality) await progress.setQuietBot(choice.quietBot);
  if (flags.smartTimers) await progress.setNoTimer(choice.noTimer);
  if (!context.mounted) return;
  final r = await Navigator.of(context, rootNavigator: true).push<String>(
    MaterialPageRoute(
      // game time counts as study time (Profile «Minutes studied»)
      builder: (_) => StudyActivity(
        child: LevelPlayPage(module: module, world: world, spec: spec, choice: choice),
      ),
    ),
  );
  if (!context.mounted) return;
  if (r == 'again') return startLevel(context, ref, module, worldIndex, n);
  if (r == 'next' && n < world.levels.length) {
    return startLevel(context, ref, module, worldIndex, n + 1);
  }
}

/// Lesson top card / end card: the episode's 5-question game.
Future<void> startEpisodeGame(BuildContext context, WidgetRef ref, int moduleId, int lessonId) async {
  final g = GamesStrings.of(context);
  final lang = gameLang(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final GameModule module;
  try {
    module = await ref.read(gameModuleProvider((moduleId, lang)).future);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(g.noEpisodeGame)));
    return;
  }
  // the lesson's reviewed pool items first, then its own quiz questions
  final byId = <String, PlayQuestion>{};
  for (final w in module.worlds) {
    for (final l in w.levels) {
      for (final q in l.pool) {
        if (q.lessonId == lessonId) byId[q.id] = q;
      }
    }
  }
  for (final q in module.resolver.lessonQuestions(lessonId, lang)) {
    byId.putIfAbsent(q.id, () => q);
  }
  if (byId.length < 3) {
    messenger?.showSnackBar(SnackBar(content: Text(g.noEpisodeGame)));
    return;
  }
  final at = module.levelOfLesson(lessonId);
  final world = at == null ? null : module.world(at.chapterRef);
  final spec = LevelSpec(
    number: at?.level ?? 1,
    planned: LevelMode.classic,
    mode: LevelMode.classic,
    pool: byId.values.toList(),
  );
  if (!context.mounted) return; // the page may be gone after the await
  final progress = ref.read(gameProgressProvider);
  await Navigator.of(context, rootNavigator: true).push<String>(
    MaterialPageRoute(
      builder: (_) => StudyActivity(child: LevelPlayPage(
        module: module,
        world: world,
        spec: spec,
        episodeLessonId: lessonId,
        choice: LevelChoice(
          length: GameLength.quick,
          botLevel: GameBot.suggest(studentAccuracy: progress.accuracy, recentWins: progress.recentWins),
          quietBot: progress.quietBot,
          noTimer: progress.noTimer,
        ),
      )),
    ),
  );
}

/// One game, then its result. Pops with 'next', 'again' or null.
class LevelPlayPage extends ConsumerStatefulWidget {
  const LevelPlayPage({
    super.key,
    required this.module,
    required this.world,
    required this.spec,
    required this.choice,
    this.episodeLessonId,
    this.random,
  });

  /// Tests only: a seeded draw (the phone uses a fresh Random every play).
  final math.Random? random;

  final GameModule module;

  /// null = an episode game of a chapter without a world (no stars saved).
  final World? world;
  final LevelSpec spec;
  final LevelChoice choice;
  final int? episodeLessonId;

  @override
  ConsumerState<LevelPlayPage> createState() => _LevelPlayPageState();
}

class _Result {
  const _Result(this.session, this.stars, this.gained, this.thirdWaits, this.seenSome);
  final GameSession session;
  final int stars, gained;
  final bool thirdWaits, seenSome;
}

class _LevelPlayPageState extends ConsumerState<LevelPlayPage> {
  late final GameSession _session;
  late final LevelMode _mode;
  late final Phase2Flags _flags;
  late final FSubject _subject;
  _Result? _result;

  GameProgress get _progress => ref.read(gameProgressProvider);
  String get _chapter => widget.world?.chapterRef ?? '';
  bool get _episode => widget.episodeLessonId != null;

  @override
  void initState() {
    super.initState();
    _flags = ref.read(phase2FlagsProvider);
    _subject = subjectForModule(widget.module.moduleId);
    final p = _progress;
    _mode = _episode ? LevelMode.classic : playedMode(widget.spec.mode, modesOn: _flags.gameModes);
    final seen = p.seen(widget.module.moduleId);
    // a NEW draw every play (founder test of build 15: «Play again» gave
    // the same game): fresh random, and never the last set of this level
    final random = widget.random ?? math.Random();
    final setKey = _episode ? 'ep:${widget.episodeLessonId}' : '$_chapter:${widget.spec.number}';
    final length = widget.choice.length;
    final qs = drawForPlay(
      widget.spec,
      questionCount(_mode, length),
      seen: seen,
      lastSet: p.lastSet(widget.module.moduleId, setKey),
      random: random,
      bacOnly: length == GameLength.bacExercise,
      // Brain V1 stage 2: this student's order (null while it is off)
      brainOrder: ref
          .read(brainGameOrderProvider(widget.module.moduleId))
          .value
          ?.order([for (final q in widget.spec.pool) (q.id, q.level)]),
    );
    // saved now: leaving mid-game also counts as «the last set»
    unawaited(p.setLastSet(widget.module.moduleId, setKey, [for (final q in qs) q.id]));
    final seed = random.nextInt(1 << 31);
    final items = itemsFor(qs, _mode, seed);
    final noTimer = _flags.smartTimers && widget.choice.noTimer && _mode != LevelMode.speedTf;
    final timers = [
      for (final q in qs)
        _mode == LevelMode.timeAttack || noTimer
            ? 0
            : GameTimers.seconds(q, _mode, smart: _flags.smartTimers),
    ];
    _session = GameSession(
      mode: _mode,
      items: items,
      timers: timers,
      target: switch (_mode) {
        LevelMode.survival => length.count,
        LevelMode.timeAttack => GameLength.normal.count,
        _ => items.length,
      },
      seenBefore: seen,
      bot: planBot(
        level: widget.choice.botLevel,
        levels: [for (final q in qs) q.level],
        timers: [for (var i = 0; i < qs.length; i++) timers[i] > 0 ? timers[i] : GameTimers.seconds(qs[i], _mode, smart: true)],
        seed: seed ^ 0x5bd1e995,
      ),
    );
    // the resume bar: this level until its result is saved (after the
    // first frame: providers are not changed while the tree builds)
    final resume = _resumeItem;
    if (resume != null) {
      final store = ref.read(resumeProvider.notifier);
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(store.started(resume)));
    }
    unawaited(P2Events.levelStarted(_subject.name, widget.spec.number, _mode.name));
    unawaited(P2Events.modePlayed(_mode.name, items.length, widget.choice.botLevel));
  }

  bool get _botTalks => _flags.botPersonality && !widget.choice.quietBot;

  /// A map level (not an episode game) = «the last unfinished game».
  ResumeItem? get _resumeItem {
    final world = widget.world;
    if (_episode || world == null) return null;
    return ResumeItem(
      kind: ResumeKind.game,
      moduleId: widget.module.moduleId,
      chapterRef: world.chapterRef,
      level: widget.spec.number,
      title: world.title,
      at: DateTime.now(),
    );
  }

  /// The chapter's lessons for «Lock it in» (cards of this world).
  List<int> get _chapterLessons {
    final ref = widget.world?.chapterRef;
    final byLesson = widget.episodeLessonId;
    if (byLesson != null) return [byLesson];
    return ref == null ? const [] : widget.module.lessonsByChapter[ref] ?? const [];
  }

  Future<void> _finished(GameSession s) async {
    final p = _progress;
    final tick = ref.read(gameProgressTickProvider.notifier); // before the await
    final resume = _resumeItem;
    if (resume != null) unawaited(ref.read(resumeProvider.notifier).finished(resume));
    final shown = [for (var i = 0; i < s.answers.length; i++) s.items[i].source.id];
    // Brain V1 (nothing while it is off): every answer of the level, its
    // level 1-3 as the difficulty; the stored question gives the skill
    unawaited(
      ref.read(brainProvider).answers([
        for (var i = 0; i < s.answers.length && i < s.items.length; i++)
          BrainAnswer(
            questionId: questionIdOfPoolId(s.items[i].source.id),
            ref: s.items[i].source.id,
            moduleId: widget.module.moduleId,
            difficulty: s.items[i].source.level,
            correct: s.answers[i] == s.items[i].correct,
            source: BrainSource.game,
          ),
      ]),
    );
    final seenSome = shown.any(s.seenBefore.contains);
    final world = widget.world;
    final total = s.target;
    final right = s.right.clamp(0, total);
    var stars = 0, gained = 0;
    var waits = false;
    final last = world == null
        ? null
        : LastPlayed(
            moduleId: widget.module.moduleId,
            chapterRef: world.chapterRef,
            level: widget.spec.number,
            worldNumber: world.number,
            worldTitle: world.title,
            subject: _subject.name,
          );
    if (last != null) {
      final out = await p.saveGame(
        moduleId: widget.module.moduleId,
        chapterRef: world!.chapterRef,
        level: widget.spec.number,
        right: right,
        total: total,
        seenIds: shown,
        last: last,
        won: s.won,
      );
      stars = out.record.stars;
      gained = out.gained;
      waits = out.thirdStarWaits;
    }
    tick.bump();
    final won = switch (s.won) {
      true => 1,
      false => 0,
      null => -1,
    };
    unawaited(P2Events.levelFinished(_subject.name, widget.spec.number, right, total, stars, won));
    if (gained > 0) unawaited(P2Events.levelUp(_subject.name, widget.spec.number, stars));
    if (_episode) unawaited(P2Events.episodeGamePlayed(_subject.name, right, total));
    if (!mounted) return;
    setState(() => _result = _Result(s, stars, gained, waits, seenSome));
  }

  Future<void> _leave() async {
    final g = GamesStrings.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (d) => FhemtFrame(
        child: AlertDialog(
          content: Text(g.leaveAsk),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(g.stay)),
            TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(g.leave)),
          ],
        ),
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final g = GamesStrings.of(context);
    final world = widget.world;
    final accent = world == null ? context.fc.subject(_subject) : context.fc.chapter(_subject, world.number - 1);
    final respectful = respectfulSubject(_subject);
    final botName = g.botName(widget.choice.botLevel);
    final r = _result;
    final Widget body;
    if (r == null) {
      body = PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _leave();
        },
        child: LevelGameView(
          session: _session,
          accent: accent,
          botName: botName,
          botLevel: widget.choice.botLevel,
          botLine: _botTalks ? g.botHello(GameBot.tier(widget.choice.botLevel), respectful: respectful) : null,
          botTalks: _botTalks,
          respectful: respectful,
          onLeave: _leave,
          onFinished: _finished,
          onReport: (item) => reportPlayedItem(
            context,
            ref,
            poolId: item.source.id,
            lessonId: item.source.lessonId,
          ),
        ),
      );
    } else {
      final s = r.session;
      final nextOpen = world != null && !_episode && widget.spec.number < world.levels.length && r.stars > 0;
      body = LevelResultView(
        stars: r.stars,
        gained: r.gained,
        right: s.right.clamp(0, s.target),
        total: s.target,
        points: s.points,
        accent: accent,
        botName: botName,
        botLevel: widget.choice.botLevel,
        botScore: s.botFinal(),
        won: s.won,
        thirdStarWaits: r.thirdWaits,
        seenSome: r.seenSome,
        botLine: _botTalks ? g.botAfter(studentWon: s.won, respectful: respectful) : null,
        reactions: _botTalks,
        onReaction: (i) => unawaited(P2Events.reactionSent('level', i)),
        onNext: nextOpen ? () => Navigator.of(context).pop('next') : null,
        onAgain: _episode ? null : () => Navigator.of(context).pop('again'),
        onMap: () => Navigator.of(context).pop(),
        // «Lock it in: 1 min of cards?» (this chapter's swipe cards)
        onLockIn: _chapterLessons.isEmpty
            ? null
            : () => context.push(
                ReelScope(moduleId: widget.module.moduleId, lessons: _chapterLessons).route(),
              ),
      );
    }
    return NavSubjectScope(
      subject: _subject,
      child: FhemtFrame(phone: true, child: Scaffold(body: body)),
    );
  }
}

/// «Open the cards for this episode».
class EpisodeCardsPage extends ConsumerWidget {
  const EpisodeCardsPage({super.key, required this.moduleId, required this.lessonId});

  final int moduleId, lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = GamesStrings.of(context);
    final subject = subjectForModule(moduleId);
    final async = ref.watch(gameModuleProvider((moduleId, gameLang(context))));
    final withIds = async.value?.resolver.lessonCardsWithIds(lessonId, gameLang(context));
    final cards = withIds == null ? null : [for (final c in withIds) (front: c.front, back: c.back)];
    return FhemtFrame(
      phone: true,
      child: Scaffold(
        appBar: AppBar(title: Text(g.thisEpisode)),
        body: switch (async) {
          AsyncData() when cards != null && cards.isNotEmpty => EpisodeCardsView(
            cards: cards,
            accent: context.fc.subject(subject),
            onDone: () => Navigator.of(context).pop(),
            onReport: (i) => showReportMistake(
              context,
              ref,
              targetType: 'card',
              targetId: '${withIds![i].id}',
              lessonId: lessonId,
            ),
          ),
          AsyncLoading() => const EpisodeCardsSkeleton(),
          _ => Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(g.noCards, textAlign: TextAlign.center))),
        },
      ),
    );
  }
}

/// The lesson's top card (switch p2_episode_cards).
class EpisodeTopCardFor extends ConsumerWidget {
  const EpisodeTopCardFor({super.key, required this.moduleId, required this.lessonId, required this.questions});

  final int moduleId, lessonId, questions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(lessonCardCountProvider(lessonId)).value ?? 0;
    if (cards == 0 && questions < 3) return const SizedBox.shrink();
    final subject = subjectForModule(moduleId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FhemtFrame(
        child: EpisodeTopCard(
          accent: context.fc.subject(subject),
          cardCount: cards,
          onOpenCards: cards == 0
              ? null
              : () {
                  unawaited(P2Events.episodeCardsOpened(subject.name, cards));
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(builder: (_) => EpisodeCardsPage(moduleId: moduleId, lessonId: lessonId)),
                  );
                },
          onPlay: questions < 3 ? null : () => startEpisodeGame(context, ref, moduleId, lessonId),
        ),
      ),
    );
  }
}
