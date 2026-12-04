import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/sounds.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'nb_events.dart';
import 'nb_models.dart';
import 'nb_report_page.dart' show NbSolvedCard;
import 'nb_repository.dart';
import 'nb_widgets.dart';

final _replayProvider = FutureProvider.autoDispose.family<NbReplay, String>(
  (ref, gameId) => ref.watch(nbRepositoryProvider).replay(gameId),
);

/// Yesterday's Night Battle, played alone against the clock. Always labelled:
/// not live, no ranking, nothing sent to the server.
class NbReplayPage extends ConsumerWidget {
  const NbReplayPage({super.key, required this.gameId});
  final String gameId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = NbStrings.of(context);
    final async = ref.watch(_replayProvider(gameId));
    void close() => context.canPop() ? context.pop() : context.go('/home');
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(s.replayShort)),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              const NbReplayBanner(),
              Expanded(
                child: async.when(
                  data: (r) => r.questions.isEmpty
                      ? _Center(text: s.replayOver)
                      : NbReplayView(replay: r, onDone: close),
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) {
                    final code = e is NbException ? e.code : 'server';
                    return _Center(
                      text: switch (code) {
                        'offline' => s.offline,
                        'replay_over' => s.replayOver,
                        'auth' => s.error('auth'),
                        _ => s.error('server'),
                      },
                      onRetry: code == 'replay_over' ? null : () => ref.invalidate(_replayProvider(gameId)),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _RPhase { round, read, answer, shown, done }

/// The local replay: round card, read time, options with the timer, then the
/// answer and its solution. Self-paced between questions.
class NbReplayView extends StatefulWidget {
  const NbReplayView({super.key, required this.replay, this.onDone});
  final NbReplay replay;
  final VoidCallback? onDone;

  @override
  State<NbReplayView> createState() => _NbReplayViewState();
}

class _NbReplayViewState extends State<NbReplayView> {
  int _i = 0;
  _RPhase _phase = _RPhase.round;
  int? _choice;
  int _left = 0;
  int _right = 0;
  Timer? _timer;

  List<NbSolved> get _qs => widget.replay.questions;
  NbSolved get _q => _qs[_i];

  @override
  void initState() {
    super.initState();
    NbEvents.replayStarted(widget.replay.subject);
    _show(0);
  }

  void _show(int i) {
    _timer?.cancel();
    final newRound = i == 0 || _qs[i - 1].round != _qs[i].round;
    setState(() {
      _i = i;
      _choice = null;
      _phase = newRound ? _RPhase.round : _RPhase.read;
    });
    if (newRound) {
      _timer = Timer(const Duration(milliseconds: 1800), _read);
    } else {
      _read();
    }
  }

  void _read() {
    if (!mounted) return;
    setState(() => _phase = _RPhase.read);
    _timer = Timer(Duration(milliseconds: _q.readMs), _open);
  }

  void _open() {
    if (!mounted) return;
    setState(() {
      _phase = _RPhase.answer;
      _left = (_q.ansMs / 1000).ceil();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) _reveal();
    });
  }

  void _pick(int c) {
    if (_phase != _RPhase.answer) return;
    HapticFeedback.mediumImpact();
    _choice = c;
    _reveal();
  }

  void _reveal() {
    _timer?.cancel();
    final ok = _choice == _q.correct;
    if (ok) _right++;
    if (_choice != null) ok ? GameSounds.right() : GameSounds.wrong();
    setState(() => _phase = _RPhase.shown);
  }

  void _next() {
    if (_i + 1 < _qs.length) {
      _show(_i + 1);
    } else {
      setState(() => _phase = _RPhase.done);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  int _mult(String round) => switch (round) {
    'final' => 2,
    'golden' => 3,
    _ => 1,
  };

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    if (_phase == _RPhase.done) {
      return _Center(
        text: '${s.replayDone(_right, _qs.length)}\n${s.notRanked}',
        action: FilledButton(onPressed: widget.onDone, child: Text(s.done)),
      );
    }
    if (_phase == _RPhase.round) {
      return NbRoundCard(name: _q.round, mult: _mult(_q.round));
    }
    final q = _q;
    NbOptState stateOf(int k) {
      if (_phase == _RPhase.shown) {
        if (k == q.correct) return NbOptState.right;
        if (k == _choice) return NbOptState.wrong;
        return NbOptState.dim;
      }
      return NbOptState.open;
    }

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
                      Text(s.questionOf(_i + 1, _qs.length), style: FType.label.copyWith(color: fc.textSoft)),
                      Text(s.round(q.round), style: FType.label.copyWith(color: fc.text)),
                    ],
                  ),
                ),
                if (_phase == _RPhase.answer) NbTimerRing(left: _left, total: (q.ansMs / 1000).ceil()),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            NbQuestionCard(text: q.text, round: q.round, bac: q.bac, fig: q.fig),
            const SizedBox(height: KSpace.md),
            if (_phase == _RPhase.read)
              Padding(
                padding: const EdgeInsets.all(KSpace.lg),
                child: Text(
                  s.readFirst,
                  textAlign: TextAlign.center,
                  style: FType.body.copyWith(color: fc.textSoft),
                ),
              )
            else
              for (var k = 0; k < q.opts.length; k++)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.sm),
                  child: NbOption(
                    key: ValueKey('nb-replay-opt-$k'),
                    label: q.opts[k],
                    letter: nbLetters[k % nbLetters.length],
                    state: stateOf(k),
                    onTap: _phase == _RPhase.answer ? () => _pick(k) : null,
                  ),
                ),
            if (_phase == _RPhase.shown) ...[
              if (_choice == null)
                Text(s.timeUp, textAlign: TextAlign.center, style: FType.bodyStrong.copyWith(color: fc.textSoft)),
              const SizedBox(height: KSpace.xs),
              NbSolvedCard(q: q, showQuestion: false),
              const SizedBox(height: KSpace.md),
              FilledButton(
                key: const ValueKey('nb-replay-next'),
                onPressed: _next,
                child: Text(_i + 1 < _qs.length ? s.next : s.done),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Center extends StatelessWidget {
  const _Center({required this.text, this.onRetry, this.action});
  final String text;
  final VoidCallback? onRetry;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: FType.headline.copyWith(color: fc.text)),
            const SizedBox(height: KSpace.md),
            if (onRetry != null) OutlinedButton(onPressed: onRetry, child: Text(NbStrings.of(context).retry)),
            ?action,
          ],
        ),
      ),
    );
  }
}
