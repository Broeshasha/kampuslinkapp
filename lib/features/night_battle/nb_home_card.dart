import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'nb_models.dart';
import 'nb_remind.dart';
import 'nb_reminder_pref.dart';
import 'nb_repository.dart';

/// The one Home card for Night Battle (switch p2_night_battle). Shown only
/// when tonight has a game for the student (or the shared game); when there
/// is none (e.g. Friday) and yesterday's game can be replayed, the same card
/// offers the labelled replay. Otherwise nothing.
class NbHomeCard extends ConsumerWidget {
  const NbHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(phase2FlagsProvider).nightBattle) {
      return const SizedBox.shrink();
    }
    final t = ref.watch(nbTonightProvider).value;
    final game = t?.game;
    final replay = t?.replay;
    if (game == null && replay == null) return const SizedBox.shrink();
    final now = ref.watch(nbNowProvider);
    final day = (t?.day ?? '').isEmpty ? algiersDay(now()) : t!.day;
    final time = nbReminderTime(game);
    return NbHomeCardView(
      game: game,
      replay: game == null ? replay : null,
      now: now,
      onOpen: () => game == null
          ? context.push('/nb/replay/${replay!.id}')
          : context.push('/nb'),
      // «Remind me» right on Home: the lobby's own code path
      reminded: ref.watch(nbReminderPrefsProvider).remindOn(day),
      reminderTime: time,
      onRemind: (on) =>
          setNbRemindTonight(context, ref, day: day, on: on, time: time),
    );
  }
}

class NbHomeCardView extends StatefulWidget {
  const NbHomeCardView({
    super.key,
    this.game,
    this.replay,
    required this.now,
    this.onOpen,
    this.reminded = false,
    this.reminderTime = '20:20',
    this.onRemind,
  });
  final NbGame? game;
  final NbGame? replay;
  final DateTime Function() now;
  final VoidCallback? onOpen;

  /// Tonight's reminder is on (shown before the game starts).
  final bool reminded;

  /// "HH:mm" of tonight's reminder (10 min before, Algiers).
  final String reminderTime;

  /// Turn tonight's reminder on / off; null = no reminder button.
  final ValueChanged<bool>? onRemind;

  @override
  State<NbHomeCardView> createState() => _NbHomeCardViewState();
}

class _NbHomeCardViewState extends State<NbHomeCardView> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.game != null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    final look = FhemtLook.of(context);
    final g = widget.game ?? widget.replay!;
    final isReplay = widget.game == null;
    final now = widget.now();
    final live = !isReplay && !now.isBefore(g.startsAt);
    final accent = isReplay ? fc.bot : fc.night;
    return Container(
      key: const ValueKey('nb-home-card'),
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.tint(accent, isReplay ? 0.12 : 0.22),
        borderRadius: BorderRadius.circular(KRadius.card),
        border: live ? Border.all(color: fc.live.withValues(alpha: 0.7)) : null,
        boxShadow: !isReplay && look.glow ? FElev.glow(accent) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: fc.tint(accent, 0.35),
                  borderRadius: BorderRadius.circular(KRadius.chip),
                ),
                child: Icon(
                  isReplay ? Icons.replay_rounded : Icons.nightlight_round,
                  color: fc.text,
                ),
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isReplay
                          ? s.replayShort
                          : (g.bacNight ? s.bacNight : s.title),
                      style: FType.label.copyWith(
                        color: fc.readable(isReplay ? fc.bot : fc.night),
                      ),
                    ),
                    Text(
                      s.subject(g.subject),
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                    Text(
                      isReplay
                          ? s.notRanked
                          : live
                          ? s.liveNow
                          : '${algiersTime(g.startsAt)} · ${s.startsIn} ${countdown(g.startsAt.difference(now))}',
                      style: FType.small.copyWith(
                        color: live ? fc.readable(fc.live) : fc.textSoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KSpace.sm),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: live ? fc.live : accent,
                  foregroundColor: FhemtColors.onColor(live ? fc.live : accent),
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                ),
                onPressed: widget.onOpen,
                child: Text(isReplay ? s.play : s.open),
              ),
            ],
          ),
          if (!isReplay && !live && widget.onRemind != null)
            Padding(
              padding: const EdgeInsets.only(top: KSpace.sm),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: widget.reminded
                    ? TextButton.icon(
                        key: const ValueKey('nb-home-reminded'),
                        style: TextButton.styleFrom(
                          foregroundColor: fc.readable(fc.success),
                          minimumSize: const Size(48, 44),
                        ),
                        // tap again = reminder off (same as the lobby switch)
                        onPressed: () => widget.onRemind!(false),
                        icon: const Icon(
                          Icons.notifications_active_rounded,
                          size: 20,
                        ),
                        label: Text('${s.reminderSet(widget.reminderTime)} ✓'),
                      )
                    : OutlinedButton.icon(
                        key: const ValueKey('nb-home-remind'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: fc.text,
                          side: BorderSide(
                            color: fc.readable(accent).withValues(alpha: 0.6),
                          ),
                          minimumSize: const Size(48, 44),
                        ),
                        onPressed: () => widget.onRemind!(true),
                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          size: 20,
                        ),
                        label: Text(s.remindMe),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
