import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/channels/channels_repository.dart'
    show channelsRepositoryProvider, myChannelsProvider;
import '../channels/channels_pages.dart' show joinedChannels;
import '../../data/unlock/unlock_stages.dart';
import '../channels/channels_suggest.dart';
import '../night_battle/nb_home_card.dart';
import '../../data/core_loop/core_loop_repository.dart';
import '../../data/core_loop/daily5_progress.dart';
import '../../data/core_loop/streak_info.dart';
import '../../data/games/game_bot.dart';
import '../../data/games/games_providers.dart';
import '../../data/home/home_repository.dart';
import '../../data/home/spot_acted.dart';
import '../../ui/fhemt/home/game_spots.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../night_battle/nb_models.dart' show algiersDay;
import '../night_battle/nb_remind.dart';
import '../night_battle/nb_reminder_pref.dart';
import '../night_battle/nb_repository.dart' show nbTonightProvider;
import '../reminders/reminder_slot_prompt.dart' show changeReminderSlot;
import '../../data/reminders/ramadan.dart' show shownReminderTime;
import '../../data/reminders/reminder_controller.dart';
import '../../ui/fhemt/home/spotlight.dart'
    show SpotSideButton, SpotSlide, SpotType;
import '../../ui/fhemt/games/episode_widgets.dart' show ContinuePlayingCard;
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../games/games_pages.dart' show GamesMapPage;
import '../../ui/fhemt/channels/channel_screens.dart' show FLoad;
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/home/home_view.dart';
import '../../ui/fhemt/streak.dart';
import '../../ui/states.dart';
import 'fhemt_frame.dart';

/// Week strip labels, Monday first (the server's week: freezes, surprise).
List<String> weekLabelsMonFirst(String lang) => switch (lang) {
  'ar' => const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'],
  'fr' => const ['L', 'M', 'M', 'J', 'V', 'S', 'D'],
  _ => const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'],
};

/// The new Home (switch p2_home_v2) on real data: spotlight + shelves from
/// the kl-home Worker (home.json, last copy kept offline), streak flame +
/// sheet from get_streak, «تحدي اليوم» card from today's file and this
/// phone's progress. Nothing sample: what the server does not send is not
/// shown.
class FhemtHomePage extends ConsumerStatefulWidget {
  const FhemtHomePage({super.key});

  @override
  ConsumerState<FhemtHomePage> createState() => _FhemtHomePageState();
}

class _FhemtHomePageState extends ConsumerState<FhemtHomePage> {
  bool _celebrating = false;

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
  }

  void _openSheet(StreakInfo info) {
    final s = FhemtStrings.of(context);
    showModalBottomSheet<void>(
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
    });
  }

  /// Under «تحدي اليوم»: the channels suggestion and «تحدَّ صديقًا» (each only
  /// when its switch is on).
  Widget? _belowDaily5() {
    final channels = _channelsCard();
    final challenge =
        ref.watch(phase2FlagsProvider).challenge &&
        ref.watch(unlockProvider).has(3);
    // Night Battle: one card, only when tonight has a game (or a replay)
    // (not twice: while tonight's game is a spotlight slide, no card)
    final nb = _nbSpot();
    final nightBattle =
        ref.watch(phase2FlagsProvider).nightBattle &&
        ref.watch(bacStreamProvider) != null &&
        (nb == null ||
            ref.watch(spotActedProvider).contains(nbSpotId(nb.gameId)) ||
            (ref.watch(homeProvider).value?.feed?.newStudent ?? false));
    final games = _continueCard();
    if (channels == null && !challenge && !nightBattle && games == null) {
      return null;
    }
    return Column(
      children: [
        ?games,
        if (nightBattle) const NbHomeCard(),
        ?channels,
        if (challenge)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: () => context.push('/challenge/new'),
              icon: const Icon(Icons.sports_kabaddi_rounded),
              label: Text(FhemtStrings.of(context).challengeFriend),
            ),
          ),
      ],
    );
  }

  /// Games (switch p2_world_map): ONE «Continue» card to the last level
  /// played; nothing before the first game (Home stays light).
  Widget? _continueCard() {
    if (!ref.watch(phase2FlagsProvider).worldMap) return null;
    if (ref.watch(bacStreamProvider) == null) return null;
    final last = ref.watch(lastPlayedProvider);
    if (last == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ContinuePlayingCard(
        subject: FSubject.parse(last.subject),
        worldNumber: last.worldNumber,
        worldTitle: last.worldTitle,
        level: last.level,
        onTap: () => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => GamesMapPage(moduleId: last.moduleId),
          ),
        ),
      ),
    );
  }

  /// Game slides for the spotlight (founder 4 Dec): only what this student
  /// has unlocked; nothing before the switches are on.
  List<SpotSlide> _gameSlides(String lang) {
    if (ref.watch(bacStreamProvider) == null) return const [];
    final flags = ref.watch(phase2FlagsProvider);
    int? botLevel, botModule;
    NewWorldSpot? world;
    if (flags.worldMap) {
      final last = ref.watch(lastPlayedProvider);
      if (last != null) {
        final progress = ref.watch(gameProgressProvider);
        botLevel = GameBot.suggest(
          studentAccuracy: progress.accuracy,
          recentWins: progress.recentWins,
        );
        botModule = last.moduleId;
        final module = ref
            .watch(gameModuleProvider((last.moduleId, lang)))
            .value;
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
    return gameSpotSlides(
      now: DateTime.now(),
      botLevel: botLevel,
      botModuleId: botModule,
      newWorld: world,
      nightBattle: _nbSpot(),
      challengeFriend: flags.challenge && ref.watch(unlockProvider).has(3),
    );
  }

  /// Tonight's Night Battle (switch p2_night_battle), from the day file.
  NbSpot? _nbSpot() {
    if (!ref.watch(phase2FlagsProvider).nightBattle) return null;
    final g = ref.watch(nbTonightProvider).value?.game;
    if (g == null) return null;
    final subject = g.subject == 'hg'
        ? FSubject.historyGeo
        : FSubject.parse(g.subject);
    return NbSpot(
      gameId: g.id,
      subject: subject,
      subjectLabel: NbStrings.of(context).subject(g.subject),
      startsAt: g.startsAt.toLocal(),
      endsAt: g.over.toLocal(),
      bacNight: g.bacNight,
    );
  }

  /// Night Battle slide before the game: «Remind me» right on the slide
  /// (the lobby's own code path); then «Reminder set 20:20 ✓» (tap = off).
  Widget? Function(SpotSlide)? _spotExtra() {
    if (!ref.watch(phase2FlagsProvider).nightBattle) return null;
    final tonight = ref.watch(nbTonightProvider).value;
    final game = tonight?.game;
    if (game == null) return null;
    final day = (tonight?.day ?? '').isEmpty
        ? algiersDay(DateTime.now())
        : tonight!.day;
    final on = ref.watch(nbReminderPrefsProvider).remindOn(day);
    final time = nbReminderTime(game);
    final s = NbStrings.of(context);
    return (slide) {
      if (slide.type != SpotType.nightBattle &&
          slide.type != SpotType.bacNight) {
        return null;
      }
      final start = slide.startsAt;
      if (start == null || !DateTime.now().isBefore(start)) return null;
      return SpotSideButton(
        key: ValueKey(on ? 'spot-nb-reminded' : 'spot-nb-remind'),
        icon: on
            ? Icons.notifications_active_rounded
            : Icons.notifications_none_rounded,
        label: on ? '${s.reminderSet(time)} ✓' : s.remindMe,
        onPressed: () =>
            setNbRemindTonight(context, ref, day: day, on: !on, time: time),
      );
    };
  }

  void _onSpot(SpotSlide slide) {
    Analytics.log('spot_tap', {'type': slide.type.name});
    unawaited(ref.read(spotActedProvider.notifier).add(slide.id));
    final module = slide.params['module'];
    if ((slide.type == SpotType.playBot || slide.type == SpotType.newWorld) &&
        module is int) {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(builder: (_) => GamesMapPage(moduleId: module)),
      );
      return;
    }
    final a = slide.action;
    // only the app's own screens; anything else is ignored
    if (a != null &&
        const ['/daily5', '/channels', '/challenge/new', '/nb'].contains(a)) {
      context.push(a);
    }
  }

  /// Joined channels (onboarding or the list): a small "My channels" row,
  /// read from the phone, at every unlock stage (bug 5 Dec: Home showed
  /// nothing of them before stage 2). Not joined yet: the suggestion card
  /// (stage 2).
  Widget? _channelsCard() {
    if (!ref.watch(phase2FlagsProvider).channels) return null;
    final mine = ref.watch(myChannelsProvider);
    if (mine.isNotEmpty) {
      final lang = FhemtStrings.of(context).lang;
      return MyChannelsRow(
        channels: joinedChannels(
          ref.read(channelsRepositoryProvider).savedIndex(),
          mine,
          lang,
        ),
        onOpen: (c) => context.push('/channels/${c.id}'),
        onAll: () => context.push('/channels'),
      );
    }
    if (!ref.watch(unlockProvider).has(2)) return null;
    final joinedAny = mine.isNotEmpty;
    _suggestChannels ??= ChannelsSuggestRule(ref.read(sharedPrefsProvider))
        .showToday(joinedAny: joinedAny);
    if (joinedAny || !_suggestChannels!) return null;
    return ChannelsSuggestCard(onOpen: () => context.push('/channels'));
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

  @override
  Widget build(BuildContext context) {
    _maybeNew();
    final info = ref.watch(streakProvider).value;
    final homeAsync = ref.watch(homeProvider);
    final home = homeAsync.value;
    final lang = FhemtStrings.of(context).lang;
    final progress = ref.watch(daily5ProgressProvider);
    final isBac = ref.watch(bacStreamProvider) != null;
    final reminder = ref.watch(reminderControllerProvider);
    final joined =
        ref.watch(phase2FlagsProvider).channels &&
        ref.watch(myChannelsProvider).isNotEmpty;
    _maybeCelebrate(info);
    final Daily5State daily5 = progress.done || (info?.daily5Today ?? false)
        ? Daily5State.done
        : progress.answers.isNotEmpty
        ? Daily5State.inProgress
        : Daily5State.ready;
    return FhemtFrame(
      child: Scaffold(
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => Future.wait([
              ref.read(streakProvider.notifier).refresh(),
              ref.read(homeProvider.notifier).refresh(lang: lang),
            ]),
            // nothing spins for more than 5 s (shared rule, ui/states.dart)
            child: SlowSwitch(
              waiting:
                  !homeAsync.hasError &&
                  (home?.load ?? FLoad.loading) == FLoad.loading,
              onRetry: () =>
                  ref.read(homeProvider.notifier).refresh(lang: lang),
              builder: (context, slow, retry) => FhemtHomeView(
                feed: home?.feed,
                // a failed Home is shown as such, never as endless skeletons
                load: slow || (homeAsync.hasError && home == null)
                    ? FLoad.error
                    : home?.load ?? FLoad.loading,
                savedAt: home?.savedAt,
                newStudent: home?.feed?.newStudent ?? false,
                onRetry: retry,
                onSpotAction: _onSpot,
                gameSlides: _gameSlides(lang),
                spotExtra: _spotExtra(),
                // joined already (e.g. in onboarding): no «join channels» slide
                actedOn: joined
                    ? {...ref.watch(spotActedProvider), 'join_channels'}
                    : ref.watch(spotActedProvider),
                now: DateTime.now(),
                onChannels:
                    ref.watch(phase2FlagsProvider).channels &&
                        (ref.watch(unlockProvider).has(2) || joined)
                    ? () => context.push('/channels')
                    : null,
                maxSlides: ref.watch(unlockProvider).has(2) ? 5 : 2,
                afterDaily5: _belowDaily5(),
                streak: info?.current ?? 0,
                streakToday: info?.todayProgress ?? 0,
                streakDone: info?.todayDone ?? false,
                onStreakTap: info == null ? null : () => _openSheet(info),
                showDaily5: isBac,
                daily5: daily5,
                daily5Done: progress.done
                    ? 5
                    : progress.answers.length.clamp(0, 5),
                onDaily5: isBac ? () => context.push('/daily5') : null,
                daily5ReminderTime: reminder != null && reminder.active
                    ? shownReminderTime(
                        reminder.studyTime,
                        ref.watch(sharedPrefsProvider),
                        DateTime.now(),
                      )
                    : null,
                onDaily5Reminder: isBac
                    ? () => changeReminderSlot(context, ref)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
