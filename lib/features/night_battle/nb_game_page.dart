import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../brain/brain_recap.dart' show showBrainRecap;
import '../../ui/fhemt/haptics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_providers.dart' show brainProvider;
import '../../data/brain/brain_service.dart';
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../data/profile/wilayas.dart';
import '../../render/compact_figure.dart';
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/motion.dart' show LiveDot, Pressable, StaggeredEntrance;
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/sounds.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart' show SlowSwitch;
import '../daily5/fhemt_frame.dart';
import 'nb_models.dart';
import 'nb_repository.dart';
import 'nb_session.dart';
import 'nb_widgets.dart';
import '../../ui/fhemt/leave_guard.dart';
import '../../ui/fhemt/celebrate.dart' show WinMoment;
import '../prompts/happy_moment.dart' show maybePromptAfterWin;

/// The live Night Battle game: one question per screen, server clock, round
/// cards, reveal with % per option, ranks, results. Reconnects by itself and
/// when the app comes back to the front (the server sends a snapshot).
class NbGamePage extends ConsumerStatefulWidget {
  const NbGamePage({super.key, required this.gameId});
  final String gameId;

  @override
  ConsumerState<NbGamePage> createState() => _NbGamePageState();
}

class _NbGamePageState extends ConsumerState<NbGamePage> with WidgetsBindingObserver {
  late final NbSession _session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final game = ref.read(nbTonightProvider).value?.byId(widget.gameId);
    final repo = ref.read(nbRepositoryProvider);
    final brain = ref.read(brainProvider);
    _session = NbSession(
      gameId: widget.gameId,
      connect: ref.read(nbConnectProvider),
      token: repo.token,
      userId: ref.read(nbUserIdProvider),
      now: ref.read(nbNowProvider),
      appVersion: ref.read(packageInfoProvider).value?.version ?? '',
      subjectHint: game?.subject ?? '',
      stream: ref.read(bacStreamProvider) ?? '',
      shared: game?.shared ?? false,
      // Brain V1 (nothing while it is off): no question ids in a Night
      // Battle, so an event only (no skill)
      onMyAnswer: (i, right, ms) {
        _recapAnswers[i] = right;
        unawaited(
          brain.answer(
            BrainAnswer(
              ref: 'nb:${widget.gameId}:$i',
              correct: right,
              timeMs: ms,
              source: BrainSource.nightBattle,
            ),
          ),
        );
      },
    );
    // Brain V1 stage 2: one kind recap line when the game ends (brain on only)
    _session.addListener(_maybeRecap);
    NbReactionMute.load();
    _session.start();
  }

  final Map<int, bool> _recapAnswers = {};
  bool _recapShown = false;
  Timer? _prompt;

  void _maybeRecap() {
    if (_recapShown || _session.stage != NbStage.ended || !mounted) return;
    _recapShown = true;
    final keys = _recapAnswers.keys.toList()..sort();
    unawaited(showBrainRecap(context, ref, [for (final k in keys) (null, _recapAnswers[k]!)]));
    // a top 3 (of more than 3 players) is a happy moment
    final end = _session.end;
    if ((end?.me?.rank ?? 99) <= 3 && (end?.n ?? 0) > 3) {
      _prompt = Timer(const Duration(seconds: 4), () {
        if (mounted) unawaited(maybePromptAfterWin(context, ref, happy: true));
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session.resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _prompt?.cancel();
    _session.removeListener(_maybeRecap);
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = ref.watch(nbTonightProvider).value?.byId(widget.gameId);
    void close() => context.canPop() ? context.pop() : context.go('/home');
    // a back swipe during the live questions asks first (lobby / results never)
    return ListenableBuilder(
      listenable: _session,
      builder: (context, child) => LeaveGuard(
        active: const {NbStage.round, NbStage.question, NbStage.reveal, NbStage.ranks}
            .contains(_session.stage),
        kind: LeaveKind.nightBattle,
        onLeave: close,
        child: child!,
      ),
      child: NbGameView(
        session: _session,
        bacNight: game?.bacNight ?? false,
        onClose: close,
        onReport: () => context.push('/nb/report/${widget.gameId}'),
      ),
    );
  }
}

/// The game screen for a [session] (real or fake).
class NbGameView extends StatefulWidget {
  const NbGameView({
    super.key,
    required this.session,
    this.bacNight = false,
    this.onClose,
    this.onReport,
  });

  final NbSession session;
  final bool bacNight;
  final VoidCallback? onClose, onReport;

  @override
  State<NbGameView> createState() => _NbGameViewState();
}

class _NbGameViewState extends State<NbGameView> {
  Timer? _tick;
  final _clock = ValueNotifier<int>(0);
  NbQPhase? _lastPhase;
  int? _soundFor;
  bool _bestAsked = false, _bestKnown = false;
  int? _bestBefore;

  /// Best score per kind (subject; Bac Night = mixed), kept on this phone.
  Future<void> _personalBest() async {
    final f = s.end?.me;
    if (_bestAsked || f == null) return;
    _bestAsked = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'nb_best_${s.subject.isEmpty ? 'all' : s.subject}';
      final before = prefs.getInt(key);
      if (before == null || f.score > before) await prefs.setInt(key, f.score);
      if (mounted) {
        setState(() {
          _bestBefore = before;
          _bestKnown = true;
        });
      }
    } catch (_) {}
  }

  NbSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.addListener(_changed);
    if (s.stage == NbStage.ended) _personalBest();
    // polish 6: the 4-a-second tick redraws only the timer ring / lobby
    // countdown; the whole page only when the question phase changes
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || (s.stage != NbStage.question && s.stage != NbStage.lobby)) return;
      _clock.value++;
      final p = s.stage == NbStage.question ? s.qPhase : null;
      if (p != _lastPhase) setState(() => _lastPhase = p);
    });
  }

  @override
  void didUpdateWidget(NbGameView old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      old.session.removeListener(_changed);
      widget.session.addListener(_changed);
    }
  }

  void _changed() {
    if (!mounted) return;
    if (s.stage == NbStage.ended) _personalBest();
    final r = s.reveal;
    if (s.stage == NbStage.reveal && r != null && _soundFor != r.i && s.myChoice != null) {
      _soundFor = r.i;
      if (s.myChoice == r.correct) {
        GameSounds.right();
        Haptics.medium(); // polish 11
      } else {
        GameSounds.wrong();
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    _clock.dispose();
    s.removeListener(_changed);
    super.dispose();
  }

  void _answer(int c) {
    Haptics.medium();
    s.answer(c);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final answering = s.stage == NbStage.question && s.qPhase == NbQPhase.answer && s.myChoice == null;
    final showBar = !answering &&
        s.stage != NbStage.ended &&
        s.stage != NbStage.error &&
        s.stage != NbStage.connecting;
    return FhemtFrame(
      phone: true,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close_rounded),
            onPressed: widget.onClose,
          ),
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(s.subject.isEmpty ? t.title : t.subject(s.subject)),
          ),
          actions: [
            if (s.me != null && s.stage != NbStage.ended)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: KSpace.md),
                child: Center(
                  child: NbPill(
                    key: const ValueKey('nb-my-score'),
                    text: '${s.me!.score}',
                    color: fc.xp,
                    icon: Icons.star_rounded,
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              Column(
                children: [
                  if (s.reconnecting)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(KSpace.sm),
                      color: fc.tint(fc.warning, 0.2),
                      child: Text(
                        t.reconnecting,
                        textAlign: TextAlign.center,
                        style: FType.label.copyWith(color: fc.text),
                      ),
                    ),
                  Expanded(child: _body(context)),
                  if (showBar)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(KSpace.md, 0, KSpace.md, KSpace.sm),
                      child: NbReactionBar(onSend: s.react),
                    ),
                ],
              ),
              Positioned.fill(child: NbFlyingReactions(stream: s.reactions.stream)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    switch (s.stage) {
      case NbStage.connecting:
        // never an endless spinner (ui/states.dart 5 s rule): no answer
        // after 5 s = "needs the internet" + Try again (it keeps trying
        // quietly meanwhile and goes on by itself when it connects)
        return SlowSwitch(
          waiting: true,
          onRetry: s.retry,
          builder: (context, slow, retry) => slow
              ? _ErrorNote(
                  code: 'offline',
                  text: t.offline,
                  onRetry: retry,
                )
              // calm: the moon and a breathing dot (no spinner)
              : Center(
                  key: const ValueKey('nb-connecting'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.nightlight_round, size: 48, color: fc.night),
                      const SizedBox(height: KSpace.md),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LiveDot(color: fc.night),
                          const SizedBox(width: KSpace.sm),
                          Text(
                            t.connecting,
                            style: FType.body.copyWith(color: fc.textSoft),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
        );
      case NbStage.error:
        return _ErrorNote(code: s.error ?? 'server', onRetry: s.error == 'server' ? s.retry : null);
      case NbStage.lobby:
        return _Lobby(session: s, bacNight: widget.bacNight, clock: _clock);
      case NbStage.round:
        return NbRoundCard(name: s.roundName, mult: s.roundMult);
      case NbStage.question:
      case NbStage.reveal:
        return _Question(session: s, onAnswer: _answer, clock: _clock);
      case NbStage.ranks:
        return _Ranks(session: s);
      case NbStage.ended:
        final results = NbResultsView(
          end: s.end!,
          total: s.questionsTotal,
          bacNight: widget.bacNight,
          bestBefore: _bestBefore,
          bestKnown: _bestKnown,
          onReport: s.end!.me == null ? null : widget.onReport,
          onDone: widget.onClose,
        );
        // polish 11: the win moment once the game is over (players only)
        if (s.end!.me == null) return results;
        return Stack(children: [results, const WinMoment()]);
    }
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.session, required this.bacNight, required this.clock});

  /// Ticks 4 times a second; only the timer parts listen.
  final ValueListenable<int> clock;
  final NbSession session;
  final bool bacNight;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final count = session.lobbyCount;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(KSpace.xl),
      child: NbColumn(
        child: Column(
          children: [
            Icon(Icons.nightlight_round, size: 56, color: fc.night),
            const SizedBox(height: KSpace.md),
            if (bacNight) ...[
              NbPill(text: t.bacNight, color: fc.flame),
              const SizedBox(height: KSpace.sm),
            ],
            Text(t.startsIn, style: FType.label.copyWith(color: fc.textSoft)),
            ValueListenableBuilder<int>(
              valueListenable: clock,
              builder: (context, _, _) => Text(
                countdown(session.untilStart),
                key: const ValueKey('nb-lobby-countdown'),
                textDirection: TextDirection.ltr,
                style: FType.number(44, color: fc.text),
              ),
            ),
            const SizedBox(height: KSpace.sm),
            if (session.questionsTotal > 0)
              Text(t.questions(session.questionsTotal), style: FType.body.copyWith(color: fc.textSoft)),
            const SizedBox(height: KSpace.lg),
            // a real number from the server only (>= 50); otherwise no number
            Text(
              count != null ? t.playersWaiting(count) : t.waitingStart,
              key: const ValueKey('nb-lobby-count'),
              textAlign: TextAlign.center,
              style: FType.bodyStrong.copyWith(color: fc.text),
            ),
            const SizedBox(height: KSpace.md),
            Text(t.rules, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
            // the game's figures, drawn once off screen so they are ready before their question
            if (session.figs.isNotEmpty)
              Offstage(
                child: Column(
                  children: [
                    for (final f in session.figs.values)
                      CompactFigure(figure: f, language: t.lang, height: 180, showCaption: false),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.session, required this.onAnswer, required this.clock});

  /// Ticks 4 times a second; only the timer parts listen.
  final ValueListenable<int> clock;
  final NbSession session;
  final void Function(int c) onAnswer;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final q = session.q!;
    final phase = session.qPhase;
    final reveal = session.reveal?.i == q.i ? session.reveal : null;
    final mine = session.myChoice;
    NbOptState stateOf(int k) {
      if (reveal != null) {
        if (k == reveal.correct) return NbOptState.right;
        if (k == mine) return NbOptState.wrong;
        return NbOptState.dim;
      }
      if (mine != null) return k == mine ? NbOptState.picked : NbOptState.dim;
      if (phase == NbQPhase.wait) return NbOptState.dim;
      return NbOptState.open;
    }

    final showOptions = phase != NbQPhase.read || reveal != null;
    final me = session.me;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.lg),
      child: NbColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.questionOf(q.i + 1, q.n),
                        style: FType.label.copyWith(color: fc.textSoft),
                      ),
                      Text(
                        t.round(q.round),
                        style: FType.label.copyWith(color: fc.text),
                      ),
                    ],
                  ),
                ),
                if (phase == NbQPhase.answer && reveal == null)
                  ValueListenableBuilder<int>(
                    valueListenable: clock,
                    builder: (context, _, _) =>
                        NbTimerRing(left: session.secondsLeft, total: q.ansMs ~/ 1000),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            NbQuestionCard(text: q.text, round: q.round, bac: q.bac, fig: q.fig),
            const SizedBox(height: KSpace.md),
            if (!showOptions)
              Padding(
                padding: const EdgeInsets.all(KSpace.lg),
                child: Text(
                  t.readFirst,
                  key: const ValueKey('nb-read'),
                  textAlign: TextAlign.center,
                  style: FType.body.copyWith(color: fc.textSoft),
                ),
              )
            else
              for (var k = 0; k < q.opts.length; k++)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.sm),
                  child: NbOption(
                    key: ValueKey('nb-opt-$k'),
                    label: q.opts[k],
                    letter: nbLetters[k % nbLetters.length],
                    state: stateOf(k),
                    pct: reveal != null && k < reveal.dist.length ? reveal.dist[k] : null,
                    onTap: stateOf(k) == NbOptState.open && phase == NbQPhase.answer ? () => onAnswer(k) : null,
                  ),
                ),
            if (reveal != null) ...[
              const SizedBox(height: KSpace.xs),
              Text(
                t.gotIt(reveal.right),
                textAlign: TextAlign.center,
                style: FType.bodyStrong.copyWith(color: fc.text),
              ),
              if (me != null && me.pts > 0)
                Text(
                  '${t.plusPoints(me.pts)} ${t.points}',
                  key: const ValueKey('nb-points'),
                  textAlign: TextAlign.center,
                  style: FType.headline.copyWith(color: fc.readable(fc.xp)),
                ),
              if (me != null && me.pts > 0 && me.speed > 0)
                Text(
                  t.speedBonus(me.speed),
                  key: const ValueKey('nb-speed'),
                  textAlign: TextAlign.center,
                  style: FType.small.copyWith(color: fc.textSoft),
                ),
            ] else if (mine != null)
              Text(
                t.locked,
                key: const ValueKey('nb-locked'),
                textAlign: TextAlign.center,
                style: FType.bodyStrong.copyWith(color: fc.readable(fc.brand)),
              )
            else if (phase == NbQPhase.wait)
              Text(
                t.timeUp,
                textAlign: TextAlign.center,
                style: FType.bodyStrong.copyWith(color: fc.textSoft),
              ),
          ],
        ),
      ),
    );
  }
}

class _Ranks extends StatelessWidget {
  const _Ranks({required this.session});
  final NbSession session;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final look = FhemtLook.of(context);
    final me = session.me;
    final top = session.top;
    // the REAL number of players, only when the server sends it (>= 50)
    final n = top?.n ?? session.reveal?.n;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(KSpace.lg),
      child: NbColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (me != null && me.rank > 0)
              Container(
                padding: const EdgeInsets.all(KSpace.lg),
                decoration: BoxDecoration(
                  color: fc.tint(fc.brand, 0.10),
                  borderRadius: BorderRadius.circular(KRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          // climbs from the old rank to the new one (reduce motion: no animation)
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: look.animate ? (me.rank + me.delta).toDouble() : me.rank.toDouble(),
                              end: me.rank.toDouble(),
                            ),
                            duration: look.d(FMotion.celebrate),
                            curve: FMotion.curveIn,
                            builder: (context, v, _) => Text(
                              t.youAre(v.round().clamp(1, 1 << 30), n),
                              key: const ValueKey('nb-rank'),
                              style: FType.title.copyWith(color: fc.text),
                            ),
                          ),
                        ),
                        if (me.delta != 0) ...[
                          const SizedBox(width: KSpace.xs),
                          Icon(
                            me.delta > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            color: me.delta > 0 ? fc.success : fc.wrong,
                            size: 22,
                          ),
                          Text(
                            '${me.delta.abs()}',
                            key: const ValueKey('nb-delta'),
                            style: FType.number(16, color: me.delta > 0 ? fc.success : fc.wrong),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: KSpace.xs),
                    Wrap(
                      spacing: KSpace.sm,
                      runSpacing: KSpace.xs,
                      children: [
                        NbPill(text: '${me.score} ${t.points}', color: fc.xp, icon: Icons.star_rounded),
                        if (me.streak >= 3)
                          NbPill(key: const ValueKey('nb-streak'), text: t.streak(me.streak), color: fc.flame),
                      ],
                    ),
                    if (me.aboveName != null && me.aboveGap != null) ...[
                      const SizedBox(height: KSpace.sm),
                      Text(
                        t.toPass(me.aboveGap!, me.aboveName!),
                        key: const ValueKey('nb-to-pass'),
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                    ],
                    if (me.belowName != null && me.belowGap != null)
                      Text(
                        t.lead(me.belowGap!, me.belowName!),
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                  ],
                ),
              ),
            if (top != null && top.top10.isNotEmpty) ...[
              const SizedBox(height: KSpace.lg),
              Text(t.top10, style: FType.headline.copyWith(color: fc.text)),
              const SizedBox(height: KSpace.xs),
              for (var k = 0; k < top.top10.length; k++)
                StaggeredEntrance(index: k, child: NbPlayerRow(rank: k + 1, player: top.top10[k])),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.code, this.onRetry, this.text});
  final String code;
  final VoidCallback? onRetry;

  /// Shown instead of the code's text (e.g. "needs the internet").
  final String? text;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    // the app's one empty / error state (night colour)
    return Center(
      child: SingleChildScrollView(
        child: KeyedSubtree(
          key: const ValueKey('nb-error'),
          child: FhemtEmptyState(
            art: code == 'offline' ? EmptyArt.offline : EmptyArt.empty,
            accent: code == 'offline' ? null : fc.night,
            title: text ?? t.error(code),
            actionLabel: onRetry == null ? null : t.retry,
            actionIcon: Icons.refresh_rounded,
            onAction: onRetry,
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ results

const _roundOrder = ['warmup', 'bac', 'core', 'final', 'golden'];

/// End of the game: my rank and score, rounds, golden, podium, top 50 (names
/// and avatars only) and the wilaya battle (averages only, never next to a
/// username).
class NbResultsView extends StatelessWidget {
  const NbResultsView({
    super.key,
    required this.end,
    required this.total,
    this.bacNight = false,
    this.bestBefore,
    this.bestKnown = false,
    this.onReport,
    this.onDone,
  });

  final NbEnd end;
  final int total;
  final bool bacNight;

  /// My best score of this kind before tonight (this phone); [bestKnown] =
  /// it was read (null then means: first game of this kind).
  final int? bestBefore;
  final bool bestKnown;
  final VoidCallback? onReport, onDone;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final me = end.me;
    Widget section(String title, List<Widget> children, {String? hint}) => Container(
      margin: const EdgeInsets.only(top: KSpace.md),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(color: fc.surface, borderRadius: BorderRadius.circular(KRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: FType.headline.copyWith(color: fc.text)),
          if (hint != null) Text(hint, style: FType.caption.copyWith(color: fc.textSoft)),
          const SizedBox(height: KSpace.xs),
          ...children,
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(KSpace.lg),
      children: [
        NbColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(t.results, style: FType.title.copyWith(color: fc.text)),
                  if (bacNight)
                    NbPill(key: const ValueKey('nb-bac-night-badge'), text: t.bacNight, color: fc.flame),
                ],
              ),
              if (me != null)
                Container(
                  margin: const EdgeInsets.only(top: KSpace.md),
                  padding: const EdgeInsets.all(KSpace.lg),
                  // calm (games polish 9 Dec): a soft tint, no glow
                  decoration: BoxDecoration(
                    color: fc.tint(fc.night, 0.10),
                    borderRadius: BorderRadius.circular(KRadius.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        end.n == null ? t.finishedRank(me.rank) : t.finished(me.rank, end.n!),
                        key: const ValueKey('nb-final-rank'),
                        style: FType.title.copyWith(color: fc.text),
                      ),
                      if (end.n != null && end.n! > 1)
                        Text(t.betterThan(me.pct), style: FType.body.copyWith(color: fc.textSoft)),
                      if (bestBefore != null || bestKnown)
                        Text(
                          bestBefore == null || me.score > bestBefore! ? t.newBest : t.personalBest(bestBefore!),
                          key: const ValueKey('nb-best'),
                          style: FType.bodyStrong.copyWith(color: fc.readable(fc.xp)),
                        ),
                      const SizedBox(height: KSpace.sm),
                      // score + right answers: one line, not two badges
                      Text(
                        '${me.score} ${t.points} · ${t.correctCount(me.correct, total > 0 ? total : me.correct)}',
                        key: const ValueKey('nb-final-score'),
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                      const SizedBox(height: KSpace.xs),
                      Wrap(
                        spacing: KSpace.sm,
                        runSpacing: KSpace.xs,
                        children: [
                          if (me.golden) NbPill(text: t.goldenOk, color: fc.xp),
                          if (me.league != null && me.league! > 0)
                            NbPill(
                              key: const ValueKey('nb-league'),
                              text: t.leaguePoints(me.league!),
                              color: fc.brand,
                              icon: Icons.shield_outlined,
                            ),
                          if (bacNight && me.rank > 10)
                            NbPill(key: const ValueKey('nb-bac-night-played'), text: t.bacNightPlayed, color: fc.flame),
                        ],
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.md),
                  child: Text(t.notPlayed, style: FType.body.copyWith(color: fc.textSoft)),
                ),
              if (me != null && bacNight && me.rank <= 10)
                Container(
                  key: const ValueKey('nb-bac-night-top10'),
                  margin: const EdgeInsets.only(top: KSpace.md),
                  padding: const EdgeInsets.all(KSpace.lg),
                  decoration: BoxDecoration(
                    color: fc.tint(fc.xp, 0.18),
                    borderRadius: BorderRadius.circular(KRadius.card),
                  ),
                  child: Text(
                    t.bacNightTop10,
                    textAlign: TextAlign.center,
                    style: FType.title.copyWith(color: fc.text),
                  ),
                ),
              if (me != null && me.rounds.isNotEmpty)
                section(t.byRound, [
                  for (final r in [..._roundOrder, ...me.rounds.keys.where((k) => !_roundOrder.contains(k))])
                    if (me.rounds.containsKey(r))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(child: Text(t.round(r), style: FType.body.copyWith(color: fc.text))),
                            Text('${me.rounds[r]}', style: FType.number(15, color: fc.text)),
                          ],
                        ),
                      ),
                ]),
              if (onReport != null) ...[
                const SizedBox(height: KSpace.md),
                Pressable(
                  child: FilledButton.icon(
                    key: const ValueKey('nb-report'),
                    style: FhemtColors.mainButton(fc.brand, minimumSize: const Size.fromHeight(52)),
                    onPressed: onReport,
                    icon: const Icon(Icons.fact_check_outlined),
                    label: Text(t.myReport),
                  ),
                ),
              ],
              if (end.podium.isNotEmpty) section(t.podium, [_Podium(players: end.podium)]),
              if (end.top50.length > 3)
                section(t.top50, [
                  for (var k = 0; k < end.top50.length; k++)
                    NbPlayerRow(rank: end.top50[k].rank ?? k + 1, player: end.top50[k]),
                ]),
              if (end.wilayas.isNotEmpty)
                section(t.wilayaBattle, hint: t.wilayaHint, [
                  for (var k = 0; k < end.wilayas.length; k++) _WilayaRow(rank: k + 1, w: end.wilayas[k]),
                ]),
              const SizedBox(height: KSpace.md),
              Pressable(
                enabled: onDone != null,
                child: FilledButton.tonal(
                  key: const ValueKey('nb-done'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: onDone,
                  child: Text(t.done),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({required this.players});
  final List<NbPlayer> players;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final medals = [fc.xp, FPalette.silverLight, FPalette.bronze];
    // 2nd, 1st, 3rd: the winner in the middle
    final order = [if (players.length > 1) 1, 0, if (players.length > 2) 2];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final k in order)
          Expanded(
            // the steps rise (3rd, 2nd, then 1st); reduce motion: drawn at once
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: look.animate ? 0 : 1, end: 1),
              duration: look.d(Duration(milliseconds: 500 + (2 - k) * 250)),
              curve: Curves.easeOutBack,
              builder: (context, v, _) => Column(
                children: [
                  Opacity(
                    opacity: v.clamp(0.0, 1.0),
                    child: NbAvatar(player: players[k], size: k == 0 ? 52 : 42),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    players[k].name,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: FType.label.copyWith(color: fc.text),
                  ),
                  Text('${players[k].score}', style: FType.number(13, color: fc.textSoft)),
                  const SizedBox(height: 4),
                  Container(
                    height: (k == 0 ? 56 : k == 1 ? 40 : 28) * v.clamp(0.05, 1.2),
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: fc.tint(medals[k], 0.45),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                    ),
                    child: v > 0.6 ? Text('${k + 1}', style: FType.number(18, color: fc.text)) : null,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _WilayaRow extends StatelessWidget {
  const _WilayaRow({required this.rank, required this.w});
  final int rank;
  final NbWilaya w;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final lang = NbStrings.of(context).lang;
    final known = wilayas.where((x) => x.code == w.code).firstOrNull;
    final name = known == null ? '${w.code}' : (lang == 'ar' ? known.ar : known.fr);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 32, child: Text('$rank', style: FType.number(14, color: fc.textSoft))),
          Expanded(child: Text(name, style: FType.body.copyWith(color: fc.text))),
          Text('${w.avg}', style: FType.number(15, color: fc.text)),
        ],
      ),
    );
  }
}
