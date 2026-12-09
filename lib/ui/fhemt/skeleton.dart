import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'fhemt_strings.dart';
import 'look.dart';
import 'tokens.dart';

/// Grey placeholder block. Shimmers, or stands still in lite / reduce
/// motion. Wrap a group in one [SkeletonShimmer] (one controller).
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    required this.height,
    this.radius = KRadius.chip,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: context.fc.surfaceRaised,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class SkeletonShimmer extends StatefulWidget {
  const SkeletonShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final look = FhemtLook.of(context);
    if (look.animate && !look.lite) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = FhemtLook.of(context);
    if (!look.animate || look.lite) return widget.child;
    final fc = context.fc;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (rect) {
          final x = -1.0 + 3 * _c.value;
          return LinearGradient(
            begin: Alignment(x - 1, 0),
            end: Alignment(x, 0),
            colors: [
              fc.surfaceRaised,
              Color.alphaBlend(
                fc.text.withValues(alpha: 0.06),
                fc.surfaceRaised,
              ),
              fc.surfaceRaised,
            ],
          ).createShader(rect);
        },
        child: child,
      ),
    );
  }
}

/// A shelf placeholder: title bar + 2 cards.
class ShelfSkeleton extends StatelessWidget {
  const ShelfSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBlock(width: 120, height: 18),
        SizedBox(height: KSpace.md),
        Row(
          children: [
            Expanded(child: SkeletonBlock(height: 110, radius: KRadius.card)),
            SizedBox(width: KSpace.md),
            Expanded(child: SkeletonBlock(height: 110, radius: KRadius.card)),
          ],
        ),
      ],
    ),
  );
}

/// A list loading (Study subjects...): [rows] card-shaped rows, one
/// shimmer (premium feel: no spinner on lists).
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.rows = 5, this.rowHeight = 76});

  final int rows;
  final double rowHeight;

  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    key: const ValueKey('list-skeleton'),
    child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(KSpace.lg),
      children: [
        const SkeletonBlock(width: 160, height: 22),
        const SizedBox(height: KSpace.lg),
        for (var i = 0; i < rows; i++) ...[
          SkeletonBlock(height: rowHeight, radius: KRadius.card),
          const SizedBox(height: KSpace.md),
        ],
      ],
    ),
  );
}

enum StateNoteKind { offline, error, empty }

/// Small, calm note: offline chip, error + retry, or an empty message.
class StateNote extends StatelessWidget {
  const StateNote({
    super.key,
    required this.kind,
    required this.text,
    this.onRetry,
  });

  final StateNoteKind kind;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    if (kind == StateNoteKind.empty) {
      return Padding(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          children: [
            Icon(Icons.wb_twilight_rounded, size: 40, color: fc.textFaint),
            const SizedBox(height: KSpace.sm),
            Text(
              text,
              textAlign: TextAlign.center,
              style: FType.body.copyWith(color: fc.textSoft),
            ),
          ],
        ),
      );
    }
    final colour = kind == StateNoteKind.error ? fc.warning : fc.textSoft;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      padding: const EdgeInsetsDirectional.fromSTEB(
        KSpace.md,
        KSpace.xs,
        KSpace.xs,
        KSpace.xs,
      ),
      constraints: const BoxConstraints(minHeight: 40),
      decoration: BoxDecoration(
        color: fc.surfaceRaised,
        borderRadius: BorderRadius.circular(FRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            kind == StateNoteKind.offline
                ? Icons.cloud_off_rounded
                : Icons.sync_problem_rounded,
            size: 16,
            color: colour,
          ),
          const SizedBox(width: KSpace.sm),
          Flexible(
            child: Text(text, style: FType.label.copyWith(color: fc.textSoft)),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(s.retry))
          else
            const SizedBox(width: KSpace.sm),
        ],
      ),
    );
  }
}

/// Subject chip: colour dot + name.
class SubjectChip extends StatelessWidget {
  const SubjectChip({super.key, required this.subject, required this.label});

  final FSubject subject;
  final String label;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fc.subjectTint(subject),
        borderRadius: BorderRadius.circular(FRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(subject.icon, size: 14, color: fc.subject(subject)),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FType.label.copyWith(color: fc.subject(subject)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chapter cover with a progress ring; gold when mastered (80%+).
class ChapterCover extends StatelessWidget {
  const ChapterCover({
    super.key,
    required this.accent,
    required this.number,
    required this.progress,
    this.size = 64,
    this.mastered = false,
  });

  final Color accent;
  final int number;
  final double progress;
  final double size;
  final bool mastered;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final ring = mastered ? fc.xp : accent;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: progress.clamp(0, 1),
              strokeWidth: 3.5,
              backgroundColor: fc.surfaceSunken,
              color: ring,
            ),
          ),
          Container(
            width: size - 12,
            height: size - 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: mastered
                    ? [FPalette.goldLight, fc.xp]
                    : [
                        accent,
                        HSLColor.fromColor(accent)
                            .withLightness(0.35)
                            .toColor(),
                      ],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              fNum(number),
              style: FType.number(
                size * 0.3,
                color: FhemtColors.onColor(mastered ? fc.xp : accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Fhemt bot · medium" / "Replay" label. Bots and replays ALWAYS show it.
class BotLabel extends StatelessWidget {
  const BotLabel({
    super.key,
    required this.text,
    this.icon = Icons.smart_toy_outlined,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      // a soft fill, no outline (games polish 9 Dec: fewer borders); the
      // label itself stays: bots are always labelled
      decoration: BoxDecoration(
        color: fc.tint(fc.bot, 0.14),
        borderRadius: BorderRadius.circular(FRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fc.bot),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FType.caption.copyWith(color: fc.bot),
            ),
          ),
        ],
      ),
    );
  }
}
