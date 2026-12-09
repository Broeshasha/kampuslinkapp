import 'package:kampuslink/ui/fhemt/motion.dart' show Pressable, WrongShake;
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/tokens.dart';
import '../../render/compact_figure.dart';
import '../../render/math_text.dart';
import '../../ui/fhemt/core/core_loop.dart' show contentDirection;
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'nb_models.dart';

/// Night Battle accent of a subject ("mixed" = the night colour).
Color nbAccent(BuildContext context, String subject) => switch (subject) {
  'maths' => context.fc.subject(FSubject.maths),
  'physics' => context.fc.subject(FSubject.physics),
  'chemistry' => context.fc.subject(FSubject.chemistry),
  'svt' => context.fc.subject(FSubject.svt),
  'hg' => context.fc.subject(FSubject.historyGeo),
  'english' => context.fc.subject(FSubject.english),
  'arabic' => context.fc.subject(FSubject.arabic),
  'french' => context.fc.subject(FSubject.french),
  _ => context.fc.night,
};

/// Content column: full width on phones, centred on tablets.
class NbColumn extends StatelessWidget {
  const NbColumn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );
}

/// Small pill: Bac Night, bac year, replay label...
class NbPill extends StatelessWidget {
  const NbPill({super.key, required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: fc.tint(color, 0.22),
        borderRadius: BorderRadius.circular(FRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fc.readable(color)),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              style: FType.label.copyWith(color: fc.readable(color)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The replay label: always visible during a replay (never looks live).
class NbReplayBanner extends StatelessWidget {
  const NbReplayBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.sm),
        color: fc.tint(fc.bot, 0.22),
        child: Row(
          children: [
            Icon(Icons.replay_rounded, size: 18, color: fc.text),
            const SizedBox(width: KSpace.sm),
            Expanded(
              child: Text(
                NbStrings.of(context).replayLabel,
                style: FType.label.copyWith(color: fc.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen round title: warm-up / bac 📜 / core / final / golden ⭐.
/// "core" is a normal round: never the bac badge.
class NbRoundCard extends StatelessWidget {
  const NbRoundCard({super.key, required this.name, required this.mult});
  final String name;
  final int mult;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    final look = FhemtLook.of(context);
    final color = switch (name) {
      'golden' => fc.xp,
      'final' => fc.live,
      'bac' => fc.warning,
      'warmup' => fc.success,
      _ => fc.brand,
    };
    final hint = s.roundHint(name);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: look.animate ? 0.85 : 1, end: 1),
          duration: look.d(FMotion.slow),
          curve: FMotion.curveIn,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.xl, vertical: KSpace.lg),
                decoration: BoxDecoration(
                  color: fc.tint(color, 0.22),
                  borderRadius: BorderRadius.circular(KRadius.card),
                  boxShadow: look.glow ? FElev.glow(color) : null,
                ),
                child: Text(
                  s.round(name),
                  key: const ValueKey('nb-round-title'),
                  textAlign: TextAlign.center,
                  style: FType.display.copyWith(color: fc.text),
                ),
              ),
              if (hint.isNotEmpty) ...[
                const SizedBox(height: KSpace.md),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: FType.body.copyWith(color: fc.textSoft),
                ),
              ],
              if (mult > 1) ...[
                const SizedBox(height: KSpace.sm),
                NbPill(text: s.mult(mult), color: color, icon: Icons.bolt_rounded),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Timer ring; red in the last 5 seconds.
class NbTimerRing extends StatelessWidget {
  const NbTimerRing({super.key, required this.left, required this.total});
  final int left, total;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final low = left <= 5;
    return Semantics(
      label: '$left',
      child: SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: total <= 0 ? 0 : (left / total).clamp(0.0, 1.0),
                strokeWidth: 4,
                backgroundColor: fc.surfaceSunken,
                color: low ? fc.wrong : fc.brand,
              ),
            ),
            Text('$left', style: FType.number(16, color: low ? fc.wrong : fc.text)),
          ],
        ),
      ),
    );
  }
}

/// The question text (Arabic + LaTeX via MathText) with its badges.
class NbQuestionCard extends StatelessWidget {
  const NbQuestionCard({super.key, required this.text, required this.round, this.bac, this.fig});
  final String text, round;
  final int? bac;

  /// Figure on top (tap to zoom with pinch), the question below.
  final Map<String, dynamic>? fig;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    // 📜 only in the bac round and only with a real bac year
    final showBac = round == 'bac' && bac != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fig != null) ...[
            CompactFigure(figure: fig!, language: s.lang, height: 180, showCaption: false),
            const SizedBox(height: KSpace.sm),
          ],
          if (showBac) ...[
            NbPill(
              key: const ValueKey('nb-bac-badge'),
              text: '📜 ${s.bacYear(bac!)}',
              color: fc.warning,
            ),
            const SizedBox(height: KSpace.sm),
          ],
          Directionality(
            textDirection: contentDirection(text),
            child: SizedBox(
              width: double.infinity,
              child: MathText(
                text,
                shrinkMath: true,
                style: FType.headline.copyWith(color: fc.text, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum NbOptState { open, picked, right, wrong, dim }

/// One answer (48 dp+ tap target). After the reveal: % of players behind it.
class NbOption extends StatelessWidget {
  const NbOption({
    super.key,
    required this.label,
    required this.letter,
    required this.state,
    this.pct,
    this.onTap,
  });

  final String label, letter;
  final NbOptState state;
  final int? pct;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final c = switch (state) {
      NbOptState.right => fc.success,
      NbOptState.wrong => fc.wrong,
      NbOptState.picked => fc.brand,
      _ => null,
    };
    final fill = switch (state) {
      NbOptState.right => fc.tint(fc.success, 0.18),
      NbOptState.wrong => fc.tint(fc.wrong, 0.16),
      NbOptState.picked => fc.tint(fc.brand, 0.16),
      _ => fc.surface,
    };
    final p = pct;
    return WrongShake(
      active: state == NbOptState.wrong,
      child: Pressable(
      enabled: onTap != null,
      child: AnimatedOpacity(
      duration: look.d(FMotion.fast),
      opacity: state == NbOptState.dim ? 0.6 : 1,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(KRadius.button),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              if (p != null)
                Positioned.fill(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: look.animate ? 0 : p / 100, end: p / 100),
                      duration: look.d(FMotion.slow),
                      builder: (context, v, _) => FractionallySizedBox(
                        widthFactor: v.clamp(0.0, 1.0),
                        child: ColoredBox(color: (c ?? fc.textSoft).withValues(alpha: 0.16)),
                      ),
                    ),
                  ),
                ),
              Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
                // open: a plain card (no outline); right / wrong / mine: a ring
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(KRadius.button),
                  border: c == null ? null : Border.all(color: c, width: 2),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: fc.surfaceSunken,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(letter, style: FType.label.copyWith(color: fc.textSoft)),
                    ),
                    const SizedBox(width: KSpace.md),
                    Expanded(
                      child: Directionality(
                        textDirection: contentDirection(label),
                        child: MathText(
                          label,
                          shrinkMath: true,
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                      ),
                    ),
                    if (p != null) ...[
                      const SizedBox(width: KSpace.sm),
                      Text('$p%', style: FType.number(14, color: fc.textSoft)),
                    ],
                    if (state == NbOptState.right) ...[
                      const SizedBox(width: KSpace.xs),
                      Icon(Icons.check_circle_rounded, color: fc.success),
                    ],
                    if (state == NbOptState.wrong) ...[
                      const SizedBox(width: KSpace.xs),
                      Icon(Icons.cancel_rounded, color: fc.wrong),
                    ],
                    if (state == NbOptState.picked) ...[
                      const SizedBox(width: KSpace.xs),
                      Icon(Icons.lock_rounded, size: 18, color: fc.brandText),
                    ],
                  ],
                ),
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

/// Letters of the 4 options (A-D everywhere: maths style).
const nbLetters = ['A', 'B', 'C', 'D', 'E', 'F'];

/// Username avatar: an emoji avatar as is, else the first letter. Never a
/// network picture during a game.
class NbAvatar extends StatelessWidget {
  const NbAvatar({super.key, required this.player, this.size = 32});
  final NbPlayer player;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final a = player.avatar;
    final emoji = a != null && a.isNotEmpty && a.runes.length <= 2 && !RegExp(r'^[\w-]+$').hasMatch(a);
    final letter = player.name.isEmpty ? '?' : player.name.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fc.tint(fc.brand, 0.25), shape: BoxShape.circle),
      child: Text(
        emoji ? a : letter,
        style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w700, color: fc.text, height: 1),
      ),
    );
  }
}

/// One line of a top list: rank, avatar, username, score. Never a wilaya.
class NbPlayerRow extends StatelessWidget {
  const NbPlayerRow({super.key, required this.rank, required this.player});
  final int rank;
  final NbPlayer player;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text('$rank', style: FType.number(14, color: fc.textSoft)),
          ),
          NbAvatar(player: player, size: 28),
          const SizedBox(width: KSpace.sm),
          Expanded(
            // usernames are short and have no spaces: wrap rather than cut
            child: Text(
              player.name,
              textDirection: TextDirection.ltr,
              // next to the avatar (the UI's start edge), not glued to the
              // score in Arabic (UI review 6 Dec)
              textAlign: Directionality.of(context) == TextDirection.rtl
                  ? TextAlign.right
                  : TextAlign.left,
              style: FType.bodyStrong.copyWith(color: fc.text),
            ),
          ),
          const SizedBox(width: KSpace.sm),
          Text('${player.score}', style: FType.number(15, color: fc.text)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ reactions

const _muteKey = 'nb_reactions_muted';

/// Reactions on / off, kept on this phone.
abstract final class NbReactionMute {
  static final muted = ValueNotifier<bool>(false);
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      muted.value = (await SharedPreferences.getInstance()).getBool(_muteKey) ?? false;
    } catch (_) {}
  }

  static Future<void> set(bool on) async {
    muted.value = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(_muteKey, on);
    } catch (_) {}
  }
}

/// Small emoji floating up from the bottom edge. Nothing when muted or when
/// reduce motion is on. Never catches taps.
class NbFlyingReactions extends StatefulWidget {
  const NbFlyingReactions({super.key, required this.stream});
  final Stream<String> stream;

  @override
  State<NbFlyingReactions> createState() => _NbFlyingReactionsState();
}

class _Fly {
  _Fly(this.emoji, this.x, this.controller);
  final String emoji;
  final double x;
  final AnimationController controller;
}

class _NbFlyingReactionsState extends State<NbFlyingReactions> with TickerProviderStateMixin {
  final _flying = <_Fly>[];
  final _rnd = Random();
  StreamSubscription<String>? _sub;
  bool _reduce = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(_add);
  }

  void _add(String e) {
    if (!mounted || NbReactionMute.muted.value || _reduce) return;
    if (_flying.length >= 12) return;
    final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
    final f = _Fly(e, 0.55 + _rnd.nextDouble() * 0.4, c);
    c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _flying.remove(f));
        c.dispose();
      }
    });
    setState(() => _flying.add(f));
    c.forward();
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final f in _flying) {
      f.controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduce = FhemtLook.of(context).reduceMotion;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            for (final f in _flying)
              AnimatedBuilder(
                animation: f.controller,
                builder: (context, _) {
                  final v = f.controller.value;
                  return PositionedDirectional(
                    start: box.maxWidth * f.x - 14,
                    bottom: 60 + v * box.maxHeight * 0.45,
                    child: Opacity(
                      opacity: (1 - v).clamp(0.0, 1.0),
                      child: Text(f.emoji, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The fixed reactions (no text) + mute. Hidden while answering.
class NbReactionBar extends StatelessWidget {
  const NbReactionBar({super.key, required this.onSend});
  final void Function(String emoji) onSend;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: NbReactionMute.muted,
      builder: (context, muted, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
        decoration: BoxDecoration(
          color: fc.surface,
          borderRadius: BorderRadius.circular(FRadius.pill),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in nbReactions)
                Semantics(
                  button: true,
                  label: s.sendReaction,
                  child: InkResponse(
                    onTap: () => onSend(e),
                    radius: 24,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(child: Text(e, style: const TextStyle(fontSize: 22))),
                    ),
                  ),
                ),
              IconButton(
                tooltip: muted ? s.unmuteReactions : s.muteReactions,
                onPressed: () => NbReactionMute.set(!muted),
                icon: Icon(
                  muted ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                  color: fc.textSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
