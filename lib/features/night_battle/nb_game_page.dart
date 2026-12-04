import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/theme/tokens.dart';
import '../../data/profile/wilayas.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/sounds.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'nb_models.dart';
import 'nb_repository.dart';
import 'nb_session.dart';
import 'nb_widgets.dart';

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
    _session = NbSession(
      gameId: widget.gameId,
      connect: ref.read(nbConnectProvider),
      token: repo.token,
      userId: ref.read(nbUserIdProvider),
      now: ref.read(nbNowProvider),
      appVersion: ref.read(packageInfoProvider).value?.version ?? '',
      subjectHint: game?.subject ?? '',
    );
    NbReactionMute.load();
    _session.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _session.resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = ref.watch(nbTonightProvider).value?.byId(widget.gameId);
    return NbGameView(
      session: _session,
      bacNight: game?.bacNight ?? false,
      onClose: () => context.canPop() ? context.pop() : context.go('/home'),
      onReport: () => context.push('/nb/report/${widget.gameId}'),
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
  int? _soundFor;

  NbSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.addListener(_changed);
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && (s.stage == NbStage.question || s.stage == NbStage.lobby)) setState(() {});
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
    final r = s.reveal;
    if (s.stage == NbStage.reveal && r != null && _soundFor != r.i && s.myChoice != null) {
      _soundFor = r.i;
      s.myChoice == r.correct ? GameSounds.right() : GameSounds.wrong();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    s.removeListener(_changed);
    super.dispose();
  }

  void _answer(int c) {
    HapticFeedback.mediumImpact();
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
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: KSpace.md),
              Text(t.connecting, style: FType.body.copyWith(color: fc.textSoft)),
            ],
          ),
        );
      case NbStage.error:
        return _ErrorNote(code: s.error ?? 'server', onRetry: s.error == 'server' ? s.retry : null);
      case NbStage.lobby:
        return _Lobby(session: s, bacNight: widget.bacNight);
      case NbStage.round:
        return NbRoundCard(name: s.roundName, mult: s.roundMult);
      case NbStage.question:
      case NbStage.reveal:
        return _Question(session: s, onAnswer: _answer);
      case NbStage.ranks:
        return _Ranks(session: s);
      case NbStage.ended:
        return NbResultsView(
          end: s.end!,
          total: s.questionsTotal,
          bacNight: widget.bacNight,
          onReport: s.end!.me == null ? null : widget.onReport,
          onDone: widget.onClose,
        );
    }
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.session, required this.bacNight});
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
            Text(
              countdown(session.untilStart),
              key: const ValueKey('nb-lobby-countdown'),
              textDirection: TextDirection.ltr,
              style: FType.number(44, color: fc.text),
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
          ],
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.session, required this.onAnswer});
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
                  NbTimerRing(left: session.secondsLeft, total: q.ansMs ~/ 1000),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            NbQuestionCard(text: q.text, round: q.round, bac: q.bac),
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
    final me = session.me;
    final top = session.top;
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
                  color: fc.tint(fc.brand, 0.18),
                  borderRadius: BorderRadius.circular(KRadius.card),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.rank, style: FType.label.copyWith(color: fc.textSoft)),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  t.rankOf(me.rank, top?.n ?? session.reveal?.n ?? me.rank),
                                  key: const ValueKey('nb-rank'),
                                  style: FType.title.copyWith(color: fc.text),
                                ),
                              ),
                              if (me.delta != 0) ...[
                                const SizedBox(width: KSpace.xs),
                                Icon(
                                  me.delta > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                                  color: me.delta > 0 ? fc.success : fc.danger,
                                  size: 20,
                                ),
                                Text(
                                  '${me.delta.abs()}',
                                  style: FType.number(14, color: me.delta > 0 ? fc.success : fc.danger),
                                ),
                              ],
                            ],
                          ),
                          if (me.streak >= 3)
                            Text(t.streak(me.streak), style: FType.label.copyWith(color: fc.readable(fc.flame))),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(t.score, style: FType.label.copyWith(color: fc.textSoft)),
                        Text('${me.score}', style: FType.number(24, color: fc.text)),
                      ],
                    ),
                  ],
                ),
              ),
            if (top != null && top.top5.isNotEmpty) ...[
              const SizedBox(height: KSpace.lg),
              Text(t.top5, style: FType.headline.copyWith(color: fc.text)),
              const SizedBox(height: KSpace.xs),
              for (var k = 0; k < top.top5.length; k++) NbPlayerRow(rank: k + 1, player: top.top5[k]),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.code, this.onRetry});
  final String code;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.nightlight_round, size: 48, color: fc.night),
            const SizedBox(height: KSpace.md),
            Text(
              t.error(code),
              key: const ValueKey('nb-error'),
              textAlign: TextAlign.center,
              style: FType.headline.copyWith(color: fc.text),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: KSpace.md),
              OutlinedButton(onPressed: onRetry, child: Text(t.retry)),
            ],
          ],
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
    this.onReport,
    this.onDone,
  });

  final NbEnd end;
  final int total;
  final bool bacNight;
  final VoidCallback? onReport, onDone;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = NbStrings.of(context);
    final look = FhemtLook.of(context);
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
                  decoration: BoxDecoration(
                    color: fc.tint(fc.night, 0.2),
                    borderRadius: BorderRadius.circular(KRadius.card),
                    boxShadow: look.glow ? FElev.glow(fc.night) : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.finished(me.rank, end.n),
                        key: const ValueKey('nb-final-rank'),
                        style: FType.title.copyWith(color: fc.text),
                      ),
                      if (end.n > 1) Text(t.betterThan(me.pct), style: FType.body.copyWith(color: fc.textSoft)),
                      const SizedBox(height: KSpace.sm),
                      Wrap(
                        spacing: KSpace.sm,
                        runSpacing: KSpace.xs,
                        children: [
                          NbPill(text: '${me.score} ${t.points}', color: fc.xp, icon: Icons.star_rounded),
                          NbPill(
                            text: t.correctCount(me.correct, total > 0 ? total : me.correct),
                            color: fc.success,
                            icon: Icons.check_rounded,
                          ),
                          if (me.golden) NbPill(text: t.goldenOk, color: fc.xp),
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
                FilledButton.icon(
                  key: const ValueKey('nb-report'),
                  onPressed: onReport,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text(t.myReport),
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
              OutlinedButton(onPressed: onDone, child: Text(t.done)),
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
    final medals = [fc.xp, const Color(0xFFB8C0CC), const Color(0xFFCD7F32)];
    // 2nd, 1st, 3rd: the winner in the middle
    final order = [if (players.length > 1) 1, 0, if (players.length > 2) 2];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final k in order)
          Expanded(
            child: Column(
              children: [
                NbAvatar(player: players[k], size: k == 0 ? 52 : 42),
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
                  height: k == 0 ? 56 : k == 1 ? 40 : 28,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fc.tint(medals[k], 0.45),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                  ),
                  child: Text('${k + 1}', style: FType.number(18, color: fc.text)),
                ),
              ],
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
