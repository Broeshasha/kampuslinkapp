import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart';
import '../../data/brain/brain_service.dart' show BrainSource;
import '../../data/core_loop/core_loop_repository.dart';
import '../../data/profile/offers.dart';
import '../../data/providers.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../data/games/game_bot.dart' show BotTier;
import '../../ui/fhemt/games_strings.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/theme.dart';
import '../../core/config/phase2_flags.dart';
import '../../data/channels/channels_repository.dart';
import '../../ui/fhemt/channels/channel_screens.dart' show JoinChannelsView;
import '../../ui/fhemt/models.dart' show FhemtChannel;
import '../../ui/fhemt/tokens.dart' show FSubject;
import '../channels/channels_pages.dart' show channelsFor;
import '../reminders/reminder_slot_prompt.dart';
import 'stream_sheets.dart';
import '../cases/report_sheet.dart' show reportPlayedItem;
import '../../ui/responsive.dart';
import '../../ui/states.dart';

/// 1.5.0 onboarding (PLAN_1.5.0 §1, behind app_config p2_onboarding):
/// "I'm preparing..." (stream) -> username -> first match (5 questions vs the
/// labelled bot) -> result -> "remind you tomorrow?" (slot, then the phone's
/// permission) -> Home. No wilaya, no motivation / download steps.
/// University = FROZEN (founder, Dec 2026): bac only, no university choice.
class FhemtOnboardingFlow extends ConsumerStatefulWidget {
  const FhemtOnboardingFlow({super.key, required this.onFinish});

  final Future<void> Function() onFinish;

  @override
  ConsumerState<FhemtOnboardingFlow> createState() => _FlowState();
}

enum _Step { stream, username, loading, match, result, reminder, channels }

class _FlowState extends ConsumerState<FhemtOnboardingFlow> {
  _Step _step = _Step.stream;
  BacStream? _picked;

  /// The picked stream in CDN paths and records ('se', 'ge'...).
  String get _stream => (_picked?.code ?? '').toLowerCase();
  late Future<List<String>> _names;
  List<GameQuestion> _questions = const [];
  List<GameQuestion> _base = const [];
  List<bool> _bot = const [];
  int _you = 0, _botScore = 0, _round = 0;
  bool _recorded = false;
  final _clock = Stopwatch();

  @override
  void initState() {
    super.initState();
    _names = _suggest();
    Analytics.log('onboarding_step', {'step': 0, 'name': 'p2_stream'});
  }

  Future<List<String>> _suggest() async {
    final api = ref.read(kampusApiProvider);
    if (api == null) return const [];
    try {
      return await api.suggestUsernames();
    } catch (_) {
      return const []; // the student can still type a name
    }
  }

  void _pick(OnboardingOffers offers, String code) {
    final b = offers.bacStreams.where((x) => x.code == code && x.active).firstOrNull;
    if (b == null) return;
    _picked = b;
    // a few KB: the first match still works if the network drops later
    unawaited(ref.read(coreLoopRepositoryProvider).prefetchFirstMatch([_stream]));
    _go(_Step.username);
  }

  Widget _streams() {
    final offers = ref.watch(onboardingOffersProvider);
    final o = offers.value;
    return StreamPickView(
      streams: o == null
          ? const []
          : streamChoices(
              o.bacStreams,
              Localizations.localeOf(context).languageCode,
              waitingFor: readWaitlist(ref.watch(sharedPrefsProvider))?.specialityId,
            ),
      notLoaded: StreamsNotLoaded(offers: offers),
      onLanguage: (code) => ref.read(localeControllerProvider.notifier).setLanguage(code),
      onPick: o == null ? null : (code) => _pick(o, code),
      onClosed: o == null
          ? null
          : () async {
              await showClosedStreams(context, ref, o);
              if (mounted) setState(() {});
            },
    );
  }

  void _go(_Step s) {
    setState(() => _step = s);
    Analytics.log('onboarding_step', {'step': s.index, 'name': 'p2_${s.name}'});
  }

  Future<UsernameProblem?> _save(String name) async {
    final stream = _picked;
    if (stream == null) return UsernameProblem.failed;
    final lang = Localizations.localeOf(context).languageCode;
    // the page may change while we wait: use the app-wide container
    final container = ProviderScope.containerOf(context, listen: false);
    final r = await saveBacStream(
      container,
      stream: stream,
      year: bacYearOf(ref.read(onboardingOffersProvider).value),
      language: lang,
      username: name,
    );
    switch (r) {
      case Ok():
        Analytics.log('username_set');
        if (mounted) unawaited(_startMatch());
        return null;
      case Err(:final failure):
        if (failure is ValidationFailure) {
          if (const {'not_offered', 'invalid_stream'}.contains(failure.code)) {
            // closed meanwhile: back to the (fresh) list
            if (mounted) _go(_Step.stream);
            return UsernameProblem.failed;
          }
          return switch (failure.code) {
            'username_taken' => UsernameProblem.taken,
            'username_not_allowed' => UsernameProblem.notAllowed,
            'invalid_username' => UsernameProblem.format,
            _ => UsernameProblem.failed,
          };
        }
        return UsernameProblem.failed;
    }
  }

  Future<void> _startMatch() async {
    _go(_Step.loading);
    final lang = Localizations.localeOf(context).languageCode;
    final qs = await ref
        .read(coreLoopRepositoryProvider)
        .loadFirstMatch(_stream, lang);
    if (!mounted) return;
    if (qs == null || qs.isEmpty) {
      // nothing reachable: never a dead end, Home it is
      Analytics.log('first_match_skipped');
      await widget.onFinish();
      return;
    }
    _base = qs.take(5).toList();
    _questions = _base;
    _newRound();
    Analytics.log('first_match_started');
    _go(_Step.match);
  }

  void _newRound() {
    _round++;
    // «Play again» (founder test of build 15: it was the exact same game):
    // the starter file has only 5 questions, so a new order and new option
    // orders every round, never the same order as the round before
    final r = Random();
    if (_round > 1) _questions = reshuffledRound(_base, r, previous: _questions);
    // the bot's answers are fixed BEFORE the game from its level (beginner)
    final seed = r.nextInt(1 << 31);
    _bot = botAnswersFor(_questions.length, 0.5, seed);
    _clock
      ..reset()
      ..start();
  }

  Future<void> _matchDone(List<int> answers, int botScore) async {
    _clock.stop();
    final repo = ref.read(coreLoopRepositoryProvider);
    final you = [
      for (var i = 0; i < answers.length && i < _questions.length; i++)
        if (answers[i] == _questions[i].correct) 1,
    ].length;
    setState(() {
      _you = you;
      _botScore = botScore;
    });
    // a full / busy phone storage must not keep a new student off the result
    await guard(() => repo.recordAnswers(_questions, answers, source: BrainSource.game));
    if (!_recorded) {
      _recorded = true; // one first match per student (the server keeps one)
      await guard(
        () => repo.recordFirstMatch(
          stream: _stream,
          score: you,
          botScore: botScore,
          seconds: _clock.elapsed.inSeconds,
        ),
      );
    }
    Analytics.log('first_match_finished', {
      'score': you,
      'won': you > botScore ? 1 : 0,
    });
    if (mounted) _go(_Step.result);
  }

  /// After the result: ask for a reminder once (skipped when reminders are
  /// already on, e.g. a re-install that restored them).
  Future<void> _afterResult() async {
    if (remindersOn(ref)) {
      await _channelsOrFinish();
      return;
    }
    _go(_Step.reminder);
  }

  Future<void> _reminderChosen(String? slot) async {
    await applyReminderSlot(ref, slot);
    if (!mounted) return;
    await _channelsOrFinish();
  }

  List<FhemtChannel> _channelList = const [];

  /// Channels on (p2_channels): «انضم لقنوات شعبتك», nothing pre-ticked, Skip.
  /// Joining never turns their pushes on.
  Future<void> _channelsOrFinish() async {
    if (ref.read(phase2FlagsProvider).channels) {
      final index = await ref.read(channelsRepositoryProvider).index();
      if (!mounted) return;
      final lang = Localizations.localeOf(context).languageCode;
      final list = [
        for (final c in channelsFor(index ?? const [], const {}, _stream, lang))
          if (c.subject != FSubject.general) c,
      ];
      if (list.isNotEmpty) {
        setState(() => _channelList = list);
        _go(_Step.channels);
        return;
      }
    }
    await widget.onFinish();
  }

  Future<void> _channelsChosen(Set<String> ids) async {
    final mine = ref.read(myChannelsProvider.notifier);
    for (final id in ids) {
      Analytics.log('channel_join');
      await mine.join(id);
    }
    await widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Widget body = switch (_step) {
      _Step.stream => _streams(),
      _Step.username => FutureBuilder<List<String>>(
        future: _names,
        builder: (context, snap) => snap.connectionState != ConnectionState.done
            // polish 5: after 5 s words + Try again (asks for names again)
            ? LoadingView(onRetry: () => setState(() => _names = _suggest()))
            : UsernameView(
                suggestions: snap.data ?? const [],
                onReroll: () {
                  Analytics.log('username_reroll');
                  return _suggest();
                },
                onSubmit: _save,
              ),
      ),
      // the first match loads (no data: skipped at once to Home); slow = words
      _Step.loading => const LoadingView(),
      _Step.match => QuizGameView(
        key: ValueKey(_round),
        mode: GameMode.firstMatch,
        questions: _questions,
        botAnswers: _bot,
        botSeconds: botDelaysFor(_questions.length, 30, _round * 7919 + _bot.length),
        botTalks: ref.read(phase2FlagsProvider).botPersonality,
        botHello: GamesStrings.of(context).botHello(BotTier.rookie, respectful: false),
        onAnswers: _matchDone,
        onReport: (q) => reportPlayedItem(
          context,
          ref,
          poolId: q.poolId,
          questionId: q.questionId,
          lessonId: q.lessonId,
        ),
      ),
      _Step.result => MatchResultView(
        you: _you,
        bot: _botScore,
        botLine: ref.read(phase2FlagsProvider).botPersonality
            ? GamesStrings.of(context).botAfter(
                studentWon: _you == _botScore ? null : _you > _botScore,
                respectful: false,
              )
            : null,
        onContinue: _afterResult,
        onPlayAgain: () {
          _newRound();
          _go(_Step.match);
        },
      ),
      _Step.reminder => Align(
        alignment: Alignment.bottomCenter,
        child: SingleChildScrollView(
          child: ReminderPromptView(onChoose: _reminderChosen),
        ),
      ),
      _Step.channels => JoinChannelsView(
        channels: _channelList,
        onDone: _channelsChosen,
      ),
    };
    return Theme(
      data: dark ? FhemtTheme.dark() : FhemtTheme.light(),
      child: FhemtLook(
        child: PopScope(
          canPop: _step == _Step.stream,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _step == _Step.username) _go(_Step.stream);
          },
          // tablets / laptops (the website): a centred column on a calm
          // background, never stretched; phones: unchanged
          child: PhoneFrame(
            width: KResponsive.form,
            child: Scaffold(
              body: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(_step), child: body),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
