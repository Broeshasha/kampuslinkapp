import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart';
import '../daily5/fhemt_frame.dart';
import 'nb_events.dart';
import 'nb_models.dart';
import 'nb_remind.dart';
import 'nb_reminder_pref.dart';
import 'nb_repository.dart';
import 'nb_widgets.dart';

/// Night Battle lobby: tonight's game for the student's stream (or the shared
/// game), countdown, reminder choice, the way in when the room opens, and
/// yesterday's labelled replay.
class NbLobbyPage extends ConsumerStatefulWidget {
  const NbLobbyPage({super.key});

  @override
  ConsumerState<NbLobbyPage> createState() => _NbLobbyPageState();
}

class _NbLobbyPageState extends ConsumerState<NbLobbyPage> {
  Timer? _tick;
  bool _logged = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(phase2FlagsProvider).nightBattle;
    final async = on ? ref.watch(nbTonightProvider) : const AsyncData<NbTonight?>(null);
    final remind = ref.watch(nbReminderPrefsProvider);
    final now = ref.watch(nbNowProvider)();
    final tonight = async.value;
    if (!_logged && on && !async.isLoading) {
      _logged = true;
      NbEvents.lobbyView(switch (tonight?.status) {
        NbStatus.game => 'game',
        NbStatus.friday => 'friday',
        NbStatus.off => 'off',
        NbStatus.noGame => 'no_game',
        _ => 'offline',
      });
    }
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(NbStrings.of(context).title)),
        body: SafeArea(
          top: false,
          child: !on || (tonight == null && !async.isLoading && !async.hasError)
              ? NbLobbyView.unavailable()
              : async.isLoading && tonight == null
              ? LoadingView(onRetry: () => ref.invalidate(nbTonightProvider))
              : RefreshIndicator(
                  onRefresh: () => ref.refresh(nbTonightProvider.future),
                  child: NbLobbyView(
                    tonight: tonight ?? NbTonight(status: NbStatus.offline, day: algiersDay(now)),
                    now: now,
                    remind: remind,
                    onRemindTonight: (v) => setNbRemindTonight(
                      context,
                      ref,
                      day: tonight?.day ?? algiersDay(now),
                      on: v,
                      time: nbReminderTime(tonight?.game),
                    ),
                    onEveryNight: (v) => setNbRemindEveryNight(
                      context,
                      ref,
                      on: v,
                      time: nbReminderTime(tonight?.game),
                    ),
                    onEnter: (g) => context.push('/nb/play/${g.id}'),
                    onReplay: (g) => context.push('/nb/replay/${g.id}'),
                    onRetry: () => ref.invalidate(nbTonightProvider),
                  ),
                ),
        ),
      ),
    );
  }
}

class NbLobbyView extends StatelessWidget {
  const NbLobbyView({
    super.key,
    required this.tonight,
    required this.now,
    required this.remind,
    this.onRemindTonight,
    this.onEveryNight,
    this.onEnter,
    this.onReplay,
    this.onRetry,
  });

  /// Switch off / not a bac student.
  static Widget unavailable() => const _Note(icon: Icons.nightlight_round, textOf: _notAvailable);

  static String _notAvailable(NbStrings s) => s.notAvailable;

  final NbTonight tonight;
  final DateTime now;
  final NbReminderPrefs remind;
  final ValueChanged<bool>? onRemindTonight, onEveryNight;
  final void Function(NbGame game)? onEnter, onReplay;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final s = NbStrings.of(context);
    final g = tonight.game;
    final replay = tonight.replay;
    final children = <Widget>[
      if (g != null) ...[
        _GameHero(
          game: g,
          now: now,
          onEnter: onEnter,
          reminded: remind.remindOn(tonight.day),
          everyNight: remind.everyNight,
          onRemindTonight: onRemindTonight,
        ),
        const SizedBox(height: KSpace.md),
        _ReminderCard(everyNight: remind.everyNight, onEveryNight: onEveryNight),
        const SizedBox(height: KSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
          child: Text(s.rules, style: FType.small.copyWith(color: context.fc.textSoft)),
        ),
      ] else
        _noGameNote(),
      if (replay != null) ...[
        const SizedBox(height: KSpace.md),
        NbReplayCard(game: replay, onPlay: onReplay == null ? null : () => onReplay!(replay)),
      ],
    ];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(KSpace.lg),
      children: [NbColumn(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))],
    );
  }
}

extension on NbLobbyView {
  Widget _noGameNote() => switch (tonight.status) {
    NbStatus.offline => _Note(icon: Icons.wifi_off_rounded, textOf: (s) => s.offline, onRetry: onRetry),
    NbStatus.friday => _Note(icon: Icons.bedtime_rounded, textOf: (s) => s.friday),
    NbStatus.off => _Note(icon: Icons.nightlight_round, textOf: (s) => s.notAvailable),
    _ => _Note(icon: Icons.bedtime_rounded, textOf: (s) => s.noGame, hintOf: (s) => s.noGameHint),
  };
}

/// Tonight's game. Always one main button (6 Dec): «Remind me» before the
/// room opens (then «Reminder set 20:20», tap again = off), «Enter» once
/// it is open.
class _GameHero extends StatelessWidget {
  const _GameHero({
    required this.game,
    required this.now,
    this.onEnter,
    this.reminded = false,
    this.everyNight = false,
    this.onRemindTonight,
  });
  final NbGame game;
  final DateTime now;
  final void Function(NbGame game)? onEnter;
  final bool reminded, everyNight;
  final ValueChanged<bool>? onRemindTonight;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    final look = FhemtLook.of(context);
    final accent = game.bacNight ? fc.night : nbAccent(context, game.subject);
    final started = !now.isBefore(game.startsAt);
    final open = !now.isBefore(game.lobbyOpens);
    return Container(
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: fc.tint(accent, 0.2),
        borderRadius: BorderRadius.circular(KRadius.card),
        boxShadow: look.glow ? FElev.glow(accent) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: KSpace.sm,
            runSpacing: KSpace.xs,
            children: [
              NbPill(text: s.title, color: fc.night, icon: Icons.nightlight_round),
              if (game.bacNight) NbPill(key: const ValueKey('nb-bac-night'), text: s.bacNight, color: fc.flame),
              if (game.shared) NbPill(text: s.sharedNight, color: fc.brand),
            ],
          ),
          const SizedBox(height: KSpace.md),
          Text(s.subject(game.subject), style: FType.title.copyWith(color: fc.text)),
          Text(
            '${s.tonightAt(algiersTime(game.startsAt))} · ${s.questions(game.n)}',
            style: FType.body.copyWith(color: fc.textSoft),
          ),
          const SizedBox(height: KSpace.lg),
          if (started)
            NbPill(text: s.liveNow, color: fc.live, icon: Icons.circle)
          else ...[
            Text(s.startsIn, style: FType.label.copyWith(color: fc.textSoft)),
            Text(
              countdown(game.startsAt.difference(now)),
              key: const ValueKey('nb-countdown'),
              textDirection: TextDirection.ltr,
              style: FType.number(36, color: fc.text),
            ),
          ],
          const SizedBox(height: KSpace.md),
          if (open)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(started ? fc.live : fc.brand),
                  foregroundColor: FhemtColors.onMain,
                ),
                onPressed: onEnter == null ? null : () => onEnter!(game),
                icon: const Icon(Icons.login_rounded),
                label: Text(s.enter),
              ),
            )
          else ...[
            SizedBox(
              width: double.infinity,
              child: reminded
                  ? OutlinedButton.icon(
                      key: const ValueKey('nb-remind-tonight'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      // «every night» keeps tonight on: change it below
                      onPressed: everyNight || onRemindTonight == null
                          ? null
                          : () => onRemindTonight!(false),
                      icon: const Icon(Icons.notifications_active_rounded),
                      label: Text(s.reminderSet(nbReminderTime(game))),
                    )
                  : FilledButton.icon(
                      key: const ValueKey('nb-remind-tonight'),
                      style: FilledButton.styleFrom(
                        backgroundColor: FhemtColors.mainFill(fc.brand),
                        foregroundColor: FhemtColors.onMain,
                      ),
                      onPressed: onRemindTonight == null ? null : () => onRemindTonight!(true),
                      icon: const Icon(Icons.notifications_none_rounded),
                      label: Text(s.remindMe),
                    ),
            ),
            const SizedBox(height: KSpace.sm),
            Text(s.opensBefore, style: FType.small.copyWith(color: fc.textSoft)),
          ],
        ],
      ),
    );
  }
}

/// «Remind me every night» (tonight's reminder is the hero's button).
class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.everyNight, this.onEveryNight});
  final bool everyNight;
  final ValueChanged<bool>? onEveryNight;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    return Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        key: const ValueKey('nb-remind-every'),
        value: everyNight,
        onChanged: onEveryNight,
        secondary: const Icon(Icons.event_repeat_rounded),
        title: Text(s.remindEveryNight),
      ),
    );
  }
}

/// Yesterday's game, clearly a replay (never looks live).
class NbReplayCard extends StatelessWidget {
  const NbReplayCard({super.key, required this.game, this.onPlay});
  final NbGame game;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: fc.bot.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NbPill(text: s.replayShort, color: fc.bot, icon: Icons.replay_rounded),
          const SizedBox(height: KSpace.sm),
          Text(s.subject(game.subject), style: FType.bodyStrong.copyWith(color: fc.text)),
          Text(
            '${s.notRanked} · ${s.replayUntil(algiersTime(game.replayEnd))}',
            style: FType.small.copyWith(color: fc.textSoft),
          ),
          const SizedBox(height: KSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.tonalIcon(
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(s.play),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.textOf, this.hintOf, this.onRetry});
  final IconData icon;
  final String Function(NbStrings s) textOf;
  final String Function(NbStrings s)? hintOf;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.xl, horizontal: KSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: fc.night),
          const SizedBox(height: KSpace.md),
          Text(textOf(s), textAlign: TextAlign.center, style: FType.headline.copyWith(color: fc.text)),
          if (hintOf != null)
            Text(hintOf!(s), textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.textSoft)),
          if (onRetry != null) ...[
            const SizedBox(height: KSpace.md),
            OutlinedButton(onPressed: onRetry, child: Text(s.retry)),
          ],
        ],
      ),
    );
  }
}
