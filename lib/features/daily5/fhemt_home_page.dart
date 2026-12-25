import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/config/founder.dart' show founderToolsProvider;
import '../../core/config/phase2_flags.dart';
import '../../core/diag/frame_stats.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/channels/channels_repository.dart'
    show channelsRepositoryProvider, myChannelsProvider;
import '../../data/core_loop/core_loop_repository.dart';
import '../../data/core_loop/daily5_progress.dart';
import '../../data/core_loop/streak_info.dart';
import '../../data/games/games_providers.dart';
import '../../data/god/app_seen.dart';
import '../../data/home/home_repository.dart';
import '../../data/home/shelves/channel_unread.dart';
import '../../data/home/shelves/home_item_prefs.dart';
import '../../data/home/shelves/local_shelves.dart';
import '../../data/home/shelves/shelf_merge.dart';
import '../../data/home/shelves/shelf_model.dart';
import '../../data/home/shelves/shelf_ranker.dart';
import '../../data/home/spot_acted.dart';
import '../../data/motivation/motivation_providers.dart' show bacReadinessProvider;
import '../../data/profile/live_division.dart' show liveDivisionProvider;
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/brain/brain_config.dart' show brainEnabledProvider;
import '../../data/brain/brain_plan_service.dart' show brainPlanProvider;
import '../brain/plan_card.dart' show BrainPlanCard;
import '../video/video_pages.dart' show HomeVideoCard;
import '../../data/reminders/ramadan.dart' show shownReminderTime;
import '../../data/reminders/reminder_controller.dart';
import '../../data/resume/resume_store.dart';
import '../../data/unlock/unlock_stages.dart';
import '../../ui/fhemt/channels/channel_screens.dart' show FLoad;
import '../../ui/fhemt/celebrate.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/haptics.dart';
import '../../ui/fhemt/home/game_spots.dart';
import '../../ui/fhemt/home/home_view.dart' show HomeShelfView;
import '../../ui/fhemt/home/spotlight.dart';
import '../../ui/fhemt/home/v2/app_art_scope.dart';
import '../../ui/fhemt/home/v2/home_v2_view.dart';
import '../../ui/fhemt/home/v2/item_menu.dart';
import '../../ui/fhemt/home/v2/shelf_views.dart';
import '../../ui/fhemt/home_strings.dart';
import '../../ui/fhemt/models.dart' show HomeShelf;
import '../../ui/fhemt/motion.dart' show FhemtExpandRoute, PressOrigin;
import '../../ui/fhemt/play_strings.dart';
import '../../ui/fhemt/streak.dart';
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../../ui/states.dart';
import '../cases/report_sheet.dart' show showReportMistake;
import '../channels/channels_pages.dart' show joinedChannels;
import '../channels/channels_suggest.dart';
import '../games/games_pages.dart' show GamesMapPage;
import '../night_battle/nb_home_card.dart';
import '../night_battle/nb_models.dart' show algiersTime;
import '../night_battle/nb_repository.dart' show nbTonightProvider;
import '../play/resume_bar.dart' show openResume, resumeLevel;
import '../prompts/happy_moment.dart' show NotifOffCard, maybePromptAfterWin;
import '../prompts/play_review_moment.dart';
import '../profile/profile_button.dart' show openProfile;
import '../profile/profile_page.dart' show DivisionCard, shownAvatarProvider;
import '../reminders/reminder_slot_prompt.dart' show changeReminderSlot;
import 'fhemt_frame.dart';
import '../../ui/responsive.dart';
import '../../data/social/buddy.dart' show buddyOnProvider, buddyProvider;
import '../../data/social/notes.dart' show notesHomeProvider, notesPublicProvider;
import '../social/buddy_home_card.dart';
import '../../data/social/desk.dart' show deskOnProvider, deskProvider;
import '../social/desk_circles.dart';
import '../social/notes_pages.dart' show NotesHomeShelf;

/// Week strip labels, Monday first (the server's week: freezes, surprise).
List<String> weekLabelsMonFirst(String lang) => switch (lang) {
  'ar' => const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'],
  'fr' => const ['L', 'M', 'M', 'J', 'V', 'S', 'D'],
  _ => const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'],
};

/// App screens a Home item may open (server routes outside this list are
/// ignored: never a dead end, never an unknown screen).
const homeRoutePrefixes = [
  '/daily5',
  '/reels',
  '/channels',
  '/challenge/new',
  '/nb',
  '/review',
  '/modules',
  '/play',
  '/profile',
  '/question/',
  '/case/',
];

bool homeRouteAllowed(String r) =>
    homeRoutePrefixes.any((p) => r == p || r.startsWith(p.endsWith('/') ? p : '$p/') || r.startsWith('$p?'));

/// The new Home (switch p2_home_v2, Home v2 part 2): local shelves from
/// this phone + server shelves from kl-home (home.json, last copy kept
/// offline), merged, filtered by the chip and ordered by the ShelfRanker.
/// Nothing sample: what neither knows is not shown.
class FhemtHomePage extends ConsumerStatefulWidget {
  const FhemtHomePage({super.key});

  @override
  ConsumerState<FhemtHomePage> createState() => _FhemtHomePageState();
}

class _FhemtHomePageState extends ConsumerState<FhemtHomePage> {
  bool _celebrating = false;
  HomeChip _chip = HomeChip.forYou;

  /// Shelves come in one after the other only in Home's first moments.
  final DateTime _shownAt = DateTime.now();

  /// Today's plan done: confetti once a day (null = not decided yet).
  bool? _confetti;

  /// The confetti decision: the first time this screen sees today's plan
  /// done, and only if not shown yet today (any screen, any run).
  bool _planConfetti(bool done) {
    if (!done) return _confetti ?? false;
    if (_confetti != null) return _confetti!;
    final show = takeOncePerDay(
      ref.read(sharedPrefsProvider),
      planConfettiKey,
      DateTime.now(),
    );
    if (show) Haptics.success();
    return _confetti = show;
  }

  /// Home scroll frame times (founder diagnostics): founder / debug only.
  bool _onFeedScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (!(kDebugMode || ref.read(founderToolsProvider))) return false;
    if (n is ScrollStartNotification) HomeScrollFrames.start();
    if (n is ScrollEndNotification) HomeScrollFrames.stop();
    return false;
  }

  /// Decided once per screen (the rule counts days, not rebuilds).
  bool? _suggestChannels;

  @override
  void initState() {
    super.initState();
    final stream = ref.read(bacStreamProvider);
    if (stream != null) {
      // tomorrow's set ready offline (a few KB a day)
      unawaited(
        ref.read(coreLoopRepositoryProvider).prefetchDaily5Ahead(stream),
      );
    }
    // Brain V1 stage 2 (nothing while it is off): today's plan is built in
    // the background 3 s after Home's first frame (compute, kept for the day)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _brainTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && ref.read(brainEnabledProvider)) {
          unawaited(ref.read(brainPlanProvider.notifier).ensure());
        }
      });
    });
  }

  Timer? _brainTimer;

  @override
  void dispose() {
    _brainTimer?.cancel();
    super.dispose();
  }

  void _openSheet(StreakInfo info) {
    final s = FhemtStrings.of(context);
    showFSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FhemtFrame(
        child: SingleChildScrollView(
          child: StreakSheetPreview(
            streak: info.current,
            answersToday: info.answersToday,
            freezes: info.freezes,
            week: info.week.length == 7
                ? info.week
                : List.filled(7, StreakDay.empty),
            weekLabels: weekLabelsMonFirst(s.lang),
          ),
        ),
      ),
    );
  }

  /// A milestone reached and not yet celebrated (on any phone): show it
  /// once, then tell the server.
  void _maybeCelebrate(StreakInfo? info) {
    final m = info?.toCelebrate;
    if (_celebrating || m == null || m.isEmpty) return;
    _celebrating = true;
    final milestone = m.last;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final streak = ref.read(streakProvider.notifier); // before the await
      await showDialog<void>(
        context: context,
        builder: (dialog) => FhemtFrame(
          child: Dialog(
            child: MilestoneCelebration(
              milestone: milestone,
              onContinue: () => Navigator.of(dialog).pop(),
            ),
          ),
        ),
      );
      Analytics.log('milestone_celebrated', {'days': milestone});
      for (final x in m) {
        await streak.celebrated(x);
      }
      _celebrating = false;
      if (!mounted) return;
      // the reminder / Telegram sheet first; the Play rating only without them
      final asked = await maybePromptAfterWin(context, ref, happy: true);
      if (!asked && mounted) await maybeAskReview(context, ref);
    });
  }

  /// One "New" moment per session, never blocking: a quiet note.
  void _maybeNew() {
    final n = ref.watch(unlockProvider).newStage;
    if (n == null) return;
    final s = FhemtStrings.of(context);
    final flags = ref.read(phase2FlagsProvider);
    final text = switch (n) {
      2 when flags.channels => s.newChannels,
      3 when flags.challenge => s.newChallenge,
      _ => null,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(unlockProvider.notifier).newShown();
      if (text == null || _newShownThisSession) return;
      _newShownThisSession = true;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(text)));
    });
  }

  static bool _newShownThisSession = false;

  // ------------------------------------------------------------ spotlight

  /// Spotlight game slides: only a newly opened world (the bot match,
  /// tonight's Night Battle and challenge a friend have their own Home
  /// tiles / card now: never twice on Home).
  List<SpotSlide> _gameSlides(String lang) {
    if (ref.watch(bacStreamProvider) == null) return const [];
    NewWorldSpot? world;
    if (ref.watch(phase2FlagsProvider).worldMap) {
      final last = ref.watch(lastPlayedProvider);
      if (last != null) {
        final progress = ref.watch(gameProgressProvider);
        final module = ref.watch(gameModuleProvider((last.moduleId, lang))).value;
        final i = module?.newlyOpenedIndex(progress);
        if (module != null && i != null) {
          final w = module.worlds[i];
          world = NewWorldSpot(
            moduleId: module.moduleId,
            chapterRef: w.chapterRef,
            number: w.number,
            title: w.title,
            subject: subjectForModule(module.moduleId),
          );
        }
      }
    }
    return gameSpotSlides(now: DateTime.now(), newWorld: world);
  }

  void _onSpot(SpotSlide slide) {
    Analytics.log('spot_tap', {'type': slide.type.name});
    unawaited(ref.read(spotActedProvider.notifier).add(slide.id));
    final module = slide.params['module'];
    if ((slide.type == SpotType.playBot || slide.type == SpotType.newWorld) &&
        module is int) {
      _openMap(module);
      return;
    }
    final a = slide.action;
    // only the app's own screens; anything else is ignored
    if (a != null &&
        const ['/daily5', '/channels', '/challenge/new', '/nb'].contains(a)) {
      context.push(a);
    }
  }

  Widget? _spotlight(HomeData? home, bool joined, String lang) {
    final feed = home?.feed;
    final acted = joined
        ? {...ref.watch(spotActedProvider), 'join_channels'}
        : ref.watch(spotActedProvider);
    final spots = orderSpotlight(
      [
        for (final j in feed?.spotlight ?? const <Map<String, dynamic>>[])
          ?SpotSlide.fromJson(j),
        ..._gameSlides(lang),
      ],
      DateTime.now(),
      actedOn: acted,
      newStudent: feed?.newStudent ?? false,
      max: ref.watch(unlockProvider).has(2) ? 5 : 2,
    );
    if (spots.isEmpty) return null;
    return SpotlightCarousel(
      slides: spots,
      now: DateTime.now(),
      offline: home?.load == FLoad.offline,
      onAction: _onSpot,
    );
  }

  // ------------------------------------------------------------- opening

  // the map grows out of the tile that opened it (premium feel)
  void _openMap(int moduleId) => Navigator.of(context, rootNavigator: true).push(
    FhemtExpandRoute<void>(
      origin: PressOrigin.take(),
      builder: (_) => GamesMapPage(moduleId: moduleId),
    ),
  );

  void _route(String r) {
    if (!r.startsWith('app:') && homeRouteAllowed(r)) {
      unawaited(context.push(r));
    }
  }

  Future<void> _openItem(ShelfItem item) async {
    Analytics.log('home_item', {'kind': item.kind.name});
    unawaited(ref.read(homeItemPrefsProvider.notifier).opened(item.id));
    final r = item.route;
    if (r == null) return;
    // channels: posts count as read only when they are seen on screen
    // inside the channel (ChannelReadStore), not when it is opened here
    switch (r) {
      case 'app:resume':
        final res = ref.read(resumeProvider);
        if (res != null) await openResume(context, ref, res);
      case 'app:level':
        final last = ref.read(lastPlayedProvider);
        if (last != null) {
          await resumeLevel(
            context,
            ref,
            moduleId: last.moduleId,
            chapterRef: last.chapterRef,
            level: last.level,
          );
        }
      case 'app:bot':
        final last = ref.read(lastPlayedProvider);
        final modules = ref.read(visibleModulesProvider).value ?? const [];
        final id = last?.moduleId ?? (modules.isEmpty ? null : modules.first.id);
        if (id != null) _openMap(id);
      default:
        if (r.startsWith('app:map:')) {
          final id = int.tryParse(r.substring(8));
          if (id != null) _openMap(id);
        } else {
          _route(r);
        }
    }
  }

  Future<void> _menu(ShelfItem item) async {
    final prefs = ref.read(homeItemPrefsProvider);
    final challengeOn =
        ref.read(phase2FlagsProvider).challenge && ref.read(unlockProvider).has(3);
    final a = await showItemMenu(
      context,
      item,
      challengeOn: challengeOn,
      saved: prefs.isSaved(item.id),
    );
    if (a == null || !mounted) return;
    final t = HomeStrings.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    switch (a) {
      case ItemMenuAction.save:
        final now = await ref.read(homeItemPrefsProvider.notifier).toggleSaved(item);
        messenger?.showSnackBar(
          SnackBar(content: Text(now ? t.savedToast : t.unsavedToast)),
        );
      case ItemMenuAction.notNow:
        await ref.read(homeItemPrefsProvider.notifier).notNow(item.id);
        messenger?.showSnackBar(SnackBar(content: Text(t.hiddenWeek)));
      case ItemMenuAction.report:
        final r = item.report;
        if (r != null && mounted) {
          await showReportMistake(context, ref, targetType: r.type, targetId: r.id);
        }
      case ItemMenuAction.challenge:
        if (!mounted) return;
        unawaited(
          context.push(
            Uri(
              path: '/challenge/new',
              queryParameters: item.subject == null ? null : {'subject': item.subject!.name},
            ).toString(),
          ),
        );
    }
  }

  // --------------------------------------------------------------- inputs

  LocalHomeInputs _inputs({
    required String lang,
    required bool isBac,
    required FSubject? planSubject,
    required String? planChapter,
    required bool joined,
    required bool spotlight,
  }) {
    final flags = ref.watch(phase2FlagsProvider);
    final progress = ref.watch(daily5ProgressProvider);
    final info = ref.watch(streakProvider).value;
    final t = HomeStrings.of(context);
    final modules = isBac
        ? ref.watch(visibleModulesProvider).value ?? const []
        : const [];
    final subjects = [
      for (final m in modules) HomeSubject(moduleId: m.id, name: m.name),
    ];
    final names = {for (final m in modules) m.id: m.name};

    // Continue: the resume bar's thing + the last level played
    final resume = <HomeResume>[];
    final res = ref.watch(resumeProvider);
    final p = PlayStrings(lang);
    String kind(ResumeKind k) => switch (k) {
      ResumeKind.lesson => p.kindLesson,
      ResumeKind.game => p.kindGame,
      ResumeKind.cards => p.kindCards,
    };
    if (res != null && res.fresh(DateTime.now())) {
      resume.add(
        HomeResume(
          id: 'resume',
          title: res.title.isNotEmpty ? res.title : names[res.moduleId] ?? kind(res.kind),
          subtitle: [kind(res.kind), ?names[res.moduleId]].join(' · '),
          route: 'app:resume',
          kind: switch (res.kind) {
            ResumeKind.lesson => ItemKind.lesson,
            ResumeKind.cards => ItemKind.cards,
            ResumeKind.game => ItemKind.level,
          },
          subject: res.moduleId > 0 ? subjectForModule(res.moduleId) : null,
          chapterId: res.chapterRef == null ? null : '${res.moduleId}-${res.chapterRef}',
        ),
      );
    }
    HomeResume? lastLevel;
    final last = flags.worldMap && isBac ? ref.watch(lastPlayedProvider) : null;
    if (last != null) {
      lastLevel = HomeResume(
        id: 'level',
        title: last.worldTitle,
        subtitle: t.level(last.level),
        route: 'app:level',
        kind: ItemKind.level,
        subject: FSubject.parse(last.subject),
        chapterId: '${last.moduleId}-${last.chapterRef}',
      );
      if (res?.kind != ResumeKind.game) resume.add(lastLevel);
    }

    // Night Battle tonight (switch p2_night_battle), from the day file
    final nbGame = flags.nightBattle && isBac
        ? ref.watch(nbTonightProvider).value?.game
        : null;

    // Channels: joined ones with their real unread state
    final channels = <HomeChannel>[];
    var unread = const <String, ChannelUnread>{};
    if (flags.channels && joined) {
      for (final c in joinedChannels(
        ref.read(channelsRepositoryProvider).savedIndex(),
        ref.watch(myChannelsProvider),
        lang,
      )) {
        channels.add(HomeChannel(id: c.id, name: c.name, subject: c.subject));
      }
      unread = ref
          .watch(channelUnreadSourceProvider)
          .unread(channels.map((c) => c.id), lang);
    }

    final readiness = <HomeReadiness>[
      if (isBac)
        for (final r in ref.watch(bacReadinessProvider).value ?? const [])
          if (r.subject.modules.isNotEmpty)
            HomeReadiness(
              key: r.subject.key,
              name: names[r.subject.modules.first] ?? r.subject.key,
              subject: subjectForModule(r.subject.modules.first),
              value: r.value,
            ),
    ];

    return LocalHomeInputs(
      bac: isBac,
      daily5Answered: progress.answers.length,
      daily5Done: progress.done || (info?.daily5Today ?? false),
      planSubject: planSubject,
      planChapter: planChapter,
      subjects: subjects,
      resume: resume,
      lastLevel: lastLevel,
      worldMap: flags.worldMap,
      challenge: flags.challenge && ref.watch(unlockProvider).has(3),
      nbTonight: nbGame != null,
      nbSubject: nbGame == null
          ? null
          : nbGame.subject == 'hg'
          ? FSubject.historyGeo
          : FSubject.parse(nbGame.subject),
      nbTime: nbGame == null ? null : algiersTime(nbGame.startsAt),
      channels: channels,
      unread: unread,
      readiness: readiness,
      league: flags.nightBattle && ref.watch(liveDivisionProvider).value != null,
      spotlight: spotlight,
      saved: ref.watch(homeItemPrefsProvider).savedItems(lang),
    );
  }

  /// Not joined any channel yet (unlock stage 2): the quiet suggestion card
  /// as the channels shelf (kept from the old Home).
  Widget? _channelsSuggest(bool joined) {
    if (!ref.watch(phase2FlagsProvider).channels || joined) return null;
    if (!ref.watch(unlockProvider).has(2)) return null;
    _suggestChannels ??= ChannelsSuggestRule(
      ref.read(sharedPrefsProvider),
    ).showToday(joinedAny: false);
    if (!_suggestChannels!) return null;
    return ChannelsSuggestCard(onOpen: () => context.push('/channels'));
  }

  Widget? _nbCard() {
    if (!ref.watch(phase2FlagsProvider).nightBattle) return null;
    final tonight = ref.watch(nbTonightProvider).value;
    if (tonight?.game == null) return null;
    return const NbHomeCard();
  }

  @override
  Widget build(BuildContext context) {
    _maybeNew();
    final info = ref.watch(streakProvider).value;
    final homeAsync = ref.watch(homeProvider);
    final home = homeAsync.value;
    final fs = FhemtStrings.of(context);
    final t = HomeStrings.of(context);
    final lang = fs.lang;
    final isBac = ref.watch(bacStreamProvider) != null;
    final flags = ref.watch(phase2FlagsProvider);
    final joined = flags.channels && ref.watch(myChannelsProvider).isNotEmpty;
    final itemPrefs = ref.watch(homeItemPrefsProvider);
    _maybeCelebrate(info);

    // server shelves (cached copy first, then the fresh one)
    final server = serverShelves(home?.feed, lang);
    HomeShelfV2? serverHero;
    for (final s in server) {
      if (s.kind == ShelfKind.hero) serverHero = s;
    }
    final last = ref.watch(lastPlayedProvider);
    final res = ref.watch(resumeProvider);
    // today's main subject: the server's plan, else what the student did last
    final planSubject = serverHero?.subject ??
        (serverHero?.data['subject'] is String
            ? FSubject.parse(serverHero!.data['subject'])
            : null) ??
        (res != null && res.moduleId > 0 ? subjectForModule(res.moduleId) : null) ??
        (last == null ? null : FSubject.parse(last.subject));
    final planChapter = serverHero?.data['chapter'] is String
        ? serverHero!.data['chapter'] as String
        : null;

    final spotlight = _spotlight(home, joined, lang);
    final suggest = _channelsSuggest(joined);
    final local = [
      ...buildLocalShelves(
        _inputs(
          lang: lang,
          isBac: isBac,
          planSubject: planSubject,
          planChapter: planChapter,
          joined: joined,
          spotlight: spotlight != null,
        ),
        t,
      ),
      if (suggest != null)
        const HomeShelfV2(id: 'channels_suggest', kind: ShelfKind.channels, embed: 'channels_suggest'),
    ];
    final nbGame = flags.nightBattle ? ref.watch(nbTonightProvider).value?.game : null;
    final unread = <String, int>{
      for (final s in local)
        if (s.kind == ShelfKind.channels)
          for (final it in s.items)
            if (it.id.startsWith('channel:')) it.id.substring(8): it.unread ?? 0,
    };
    final ctx = ShelfContext(
      now: DateTime.now(),
      chip: _chip,
      planSubject: planSubject,
      nbSubject: nbGame == null
          ? null
          : nbGame.subject == 'hg'
          ? FSubject.historyGeo
          : FSubject.parse(nbGame.subject),
      unread: {
        for (final e in unread.entries) 'channel:${e.key}': e.value,
      },
      recentOpens: itemPrefs.opens,
      hidden: itemPrefs.hiddenAt(DateTime.now()),
      newStudent: home?.feed?.newStudent ?? false,
    );
    final shelves = ref
        .watch(shelfRankerProvider)
        .rank(mergeShelves(local, server), ctx);
    HomeShelfV2? hero;
    for (final s in shelves) {
      if (s.kind == ShelfKind.hero) hero = s;
    }

    final modules = isBac
        ? ref.watch(visibleModulesProvider).value ?? const []
        : const [];
    final reminder = ref.watch(reminderControllerProvider);
    final reminderTime = isBac && reminder != null && reminder.active
        ? shownReminderTime(
            reminder.studyTime,
            ref.watch(sharedPrefsProvider),
            DateTime.now(),
          )
        : null;

    return FhemtFrame(
      child: Scaffold(
        // nothing spins for more than 5 s (shared rule, ui/states.dart)
        body: SlowSwitch(
            waiting:
                !homeAsync.hasError &&
                (home?.load ?? FLoad.loading) == FLoad.loading &&
                shelves.isEmpty,
            onRetry: () => ref.read(homeProvider.notifier).refresh(lang: lang),
            builder: (context, slow, retry) => AppArtScope(
              // chapter pictures + the student's modules / current chapters
              child: HomeV2View(
                shelves: shelves,
                // pull down: the ف mark (brief E), refreshes Home + streak
                onRefresh: () => Future.wait([
                  ref.read(streakProvider.notifier).refresh(),
                  ref.read(homeProvider.notifier).refresh(lang: lang),
                  if (ref.read(buddyOnProvider))
                    ref.read(buddyProvider.notifier).refresh(force: true),
                  if (ref.read(deskOnProvider)) ref.read(deskProvider.notifier).refresh(force: true),
                  if (ref.read(notesPublicProvider)) ref.refresh(notesHomeProvider.future).then((_) {}, onError: (_) {}),
                ]),
                entrance:
                    DateTime.now().difference(_shownAt) <
                    const Duration(milliseconds: 1500),
                celebrate: _planConfetti(hero?.data['done'] == true),
                onScroll: _onFeedScroll,
                chips: isBac
                    ? homeChips(t, [
                        for (final m in modules) (subjectForModule(m.id), m.name),
                      ])
                    : const [],
                chip: _chip,
                onChip: (c) => setState(() => _chip = c == _chip ? HomeChip.forYou : c),
                tintSubject: _chip.subject ?? hero?.subject ?? planSubject,
                now: DateTime.now(),
                // a failed Home is shown as such, never as endless skeletons
                load: slow || (homeAsync.hasError && home == null)
                    ? (shelves.isEmpty ? FLoad.error : FLoad.ready)
                    : home?.load ?? FLoad.loading,
                savedAt: home?.savedAt,
                onRetry: retry,
                streak: info?.current ?? 0,
                streakToday: info?.todayProgress ?? 0,
                streakDone: info?.todayDone ?? false,
                onStreakTap: info == null ? null : () => _openSheet(info),
                unreadTotal: ctx.totalUnread,
                onBell: flags.channels && (ref.watch(unlockProvider).has(2) || joined)
                    ? () => context.push('/channels')
                    : null,
                // Nav V2: the profile lives behind the avatar (no Me tab)
                avatarId: ref.watch(shownAvatarProvider),
                onAvatar: () => openProfile(context),
                actions: ShelfActions(
                  onItem: _openItem,
                  onMenu: _menu,
                  onRoute: _route,
                  onHero: () => _route(
                    hero?.data['route'] is String ? hero!.data['route'] as String : '/daily5',
                  ),
                  onBonus: () => _route('/reels'),
                  reminderTime: reminderTime,
                  onReminder: isBac ? () => changeReminderSlot(context, ref) : null,
                ),
                // Brain V1 stage 2: today's plan first (brain on + a plan only)
                planCard: ref.watch(brainEnabledProvider) && ref.watch(brainPlanProvider).value != null
                    ? const BrainPlanCard()
                    : null,
                videoCard: const HomeVideoCard(),
                deskRow: ref.watch(deskOnProvider) ? const DeskCircles() : null, // switch social_desk
                buddyCard: ref.watch(buddyOnProvider) || ref.watch(notesPublicProvider)
                    ? Column(
                        children: [
                          if (ref.watch(buddyOnProvider)) const BuddyHomeCard(),
                          const NotesHomeShelf(), // switch social_notes_public
                        ],
                      )
                    : null,
                noticeCard: const NotifOffCard(),
                onFirstCard: () => unawaited(AppSeen.bump('home_first')),
                embeds: {
                  'nb': ?_nbCard(),
                  'league': const DivisionCard(),
                  'spotlight': ?spotlight,
                  'channels_suggest': ?suggest,
                },
                legacy: (raw) => HomeShelfView(
                  shelf: HomeShelf(
                    id: '${raw['id'] ?? raw['type']}',
                    type: '${raw['type']}',
                    raw: raw,
                  ),
                  now: DateTime.now(),
                  offline: home?.load == FLoad.offline,
                ),
              ),
            ),
          ),
      ),
    );
  }
}
