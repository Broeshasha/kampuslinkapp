import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../ui/fhemt/motion.dart';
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
    final g = widget.game ?? widget.replay!;
    final isReplay = widget.game == null;
    final now = widget.now();
    final live = !isReplay && !now.isBefore(g.startsAt);
    final accent = isReplay ? fc.bot : fc.night;
    final left = g.startsAt.difference(now);
    // one calm status line: the time; the ticking countdown only in the
    // last hour (the lobby has the big one)
    final status = isReplay
        ? '${s.subject(g.subject)} · ${s.notRanked}'
        : live
        ? s.subject(g.subject)
        : '${s.subject(g.subject)} · ';
    final lastHour = !isReplay && !live && left <= const Duration(hours: 1);
    final remind = !isReplay && !live && widget.onRemind != null;
    return Pressable(
      enabled: widget.onOpen != null,
      child: Material(
        key: const ValueKey('nb-home-card'),
        color: fc.tint(accent, 0.10),
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                KSpace.md,
                KSpace.sm,
                KSpace.sm,
                KSpace.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: fc.tint(accent, 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isReplay
                          ? Icons.replay_rounded
                          : Icons.nightlight_round,
                      size: 22,
                      color: fc.readable(accent),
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
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                        Row(
                          children: [
                            if (live) ...[
                              LiveDot(
                                key: const ValueKey('nb-home-live'),
                                color: fc.live,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                s.liveNow,
                                style: FType.label.copyWith(
                                  color: fc.readable(fc.live),
                                ),
                              ),
                              Text(
                                ' · ',
                                style: FType.small.copyWith(
                                  color: fc.textSoft,
                                ),
                              ),
                            ],
                            Flexible(
                              child: Text.rich(
                                TextSpan(
                                  text: status,
                                  children: [
                                    if (lastHour)
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.middle,
                                        child: Padding(
                                          padding: const EdgeInsetsDirectional.only(end: 2),
                                          child: Icon(
                                            Icons.timer_outlined,
                                            size: 14,
                                            color: fc.textSoft,
                                            semanticLabel: s.startsIn,
                                          ),
                                        ),
                                      ),
                                    if (!isReplay && !live)
                                      TextSpan(
                                        text: lastHour
                                            ? countdown(left)
                                            : algiersTime(g.startsAt),
                                      ),
                                  ],
                                ),
                                style: FType.small.copyWith(
                                  color: fc.textSoft,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KSpace.sm),
                  if (remind)
                    _SmallAction(
                      key: ValueKey(
                        widget.reminded ? 'nb-home-reminded' : 'nb-home-remind',
                      ),
                      // tap again = reminder off (same as the lobby switch)
                      onPressed: () => widget.onRemind!(!widget.reminded),
                      icon: widget.reminded
                          ? Icons.notifications_active_rounded
                          : Icons.notifications_none_rounded,
                      label: widget.reminded
                          ? '${widget.reminderTime} ✓'
                          : s.remindMe,
                      semantics: widget.reminded
                          ? s.reminderSet(widget.reminderTime)
                          : null,
                      color: widget.reminded ? fc.success : accent,
                    )
                  else
                    _SmallAction(
                      key: const ValueKey('nb-home-open'),
                      onPressed: widget.onOpen,
                      label: isReplay ? s.play : s.open,
                      color: accent,
                      // live: the one strong button of the card
                      main: live,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's one small action: a soft pill (Remind me / 20:20 ✓ / Play),
/// or a filled one when the game is live. 44 dp high, 48 dp touch.
class _SmallAction extends StatelessWidget {
  const _SmallAction({
    super.key,
    required this.label,
    required this.color,
    this.onPressed,
    this.icon,
    this.semantics,
    this.main = false,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? semantics;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final style = FilledButton.styleFrom(
      backgroundColor: main ? FhemtColors.mainFill(color) : fc.tint(color, 0.16),
      foregroundColor: main ? FhemtColors.onMain : fc.readable(color),
      minimumSize: const Size(48, 44),
      padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
      textStyle: fFont(FType.label),
    );
    final button = icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
          );
    return Pressable(
      enabled: onPressed != null,
      child: semantics == null
          ? button
          : Semantics(label: semantics, excludeSemantics: true, button: true, child: button),
    );
  }
}
