import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'fhemt_logo.dart';
import 'look.dart';
import 'motion.dart';
import 'tokens.dart';

/// What an empty / error screen shows (one drawing each).
enum EmptyArt {
  /// Nothing here yet (Home, a list).
  empty(Icons.auto_awesome_rounded),

  /// Swipe cards (Reels) not on the phone yet.
  cards(Icons.style_rounded),

  /// Games not open yet (Play tab).
  games(Icons.sports_esports_rounded),

  /// No channel joined.
  channels(Icons.campaign_rounded),

  /// No connection.
  offline(Icons.cloud_off_rounded),

  /// Something failed.
  error(Icons.refresh_rounded);

  const EmptyArt(this.icon);
  final IconData icon;
}

/// The one illustrated empty / error state of the new look (brief E): a
/// small vector drawing (no picture file: soft disc, two tilted cards,
/// amber sparkles, the subject icon), a title, an optional line and one
/// optional button. [compact] = inside a list (smaller drawing).
/// Text wraps (never cut at 1.3), centred, RTL-safe.
class FhemtEmptyState extends StatelessWidget {
  const FhemtEmptyState({
    super.key,
    required this.art,
    required this.title,
    this.body,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.accent,
    this.compact = false,
  });

  final EmptyArt art;
  final String title;
  final String? body;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// Drawing colour; null = brand (warning colour for [EmptyArt.error]).
  final Color? accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final a =
        accent ??
        switch (art) {
          EmptyArt.error => fc.warning,
          EmptyArt.offline => fc.textSoft,
          EmptyArt.games => FhemtLogo.amber,
          _ => fc.brand,
        };
    final size = compact ? 96.0 : 148.0;
    final label = actionLabel;
    return Padding(
      key: ValueKey('empty-${art.name}'),
      padding: EdgeInsets.symmetric(
        horizontal: KSpace.xl,
        vertical: compact ? KSpace.md : KSpace.xxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _EmptyArtView(art: art, accent: a, size: size),
          SizedBox(height: compact ? KSpace.sm : KSpace.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: (compact ? FType.bodyStrong : FType.title).copyWith(
              color: fc.text,
            ),
          ),
          if (body != null && body!.isNotEmpty) ...[
            const SizedBox(height: KSpace.xs),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: (compact ? FType.small : FType.body).copyWith(
                color: fc.textSoft,
              ),
            ),
          ],
          if (label != null && onAction != null) ...[
            SizedBox(height: compact ? KSpace.md : KSpace.xl),
            Pressable(
              child: FilledButton.icon(
                key: const ValueKey('empty-action'),
                // the drawing may be grey / amber: the button stays brand
                style: FhemtColors.mainButton(
                  fc.brand,
                  minimumSize: const Size(160, 48),
                ),
                onPressed: onAction,
                icon: Icon(
                  actionIcon ??
                      (art == EmptyArt.error || art == EmptyArt.offline
                          ? Icons.refresh_rounded
                          : Icons.arrow_forward_rounded),
                ),
                label: Text(label),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyArtView extends StatelessWidget {
  const _EmptyArtView({
    required this.art,
    required this.accent,
    required this.size,
  });

  final EmptyArt art;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final drawing = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: EmptyArtPainter(
          accent: accent,
          surface: fc.surface,
          hairline: fc.hairline,
          dark: fc.isDark,
        ),
        child: Center(
          child: Icon(
            art.icon,
            size: size * 0.3,
            color: fc.readable(accent),
          ),
        ),
      ),
    );
    if (!look.animate) return drawing;
    // a gentle pop-in, once
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: FSpring.popTime,
      curve: FSpring.pop,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: drawing,
    );
  }
}

/// The drawing: soft disc, two tilted cards behind the icon, sparkles.
/// Flat colours only (fine in lite mode), sharp at any size.
class EmptyArtPainter extends CustomPainter {
  const EmptyArtPainter({
    required this.accent,
    required this.surface,
    required this.hairline,
    required this.dark,
  });

  final Color accent, surface, hairline;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final p = Paint()..isAntiAlias = true;

    // soft disc
    canvas.drawCircle(
      c,
      r * 0.92,
      p..color = accent.withValues(alpha: dark ? 0.16 : 0.12),
    );
    canvas.drawCircle(
      c,
      r * 0.66,
      p..color = accent.withValues(alpha: dark ? 0.12 : 0.08),
    );

    // two tilted cards
    void card(double angle, Offset shift, double alpha) {
      canvas.save();
      canvas.translate(c.dx + shift.dx * r, c.dy + shift.dy * r);
      canvas.rotate(angle);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: r * 0.78,
        height: r * 0.98,
      );
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(r * 0.14));
      canvas.drawRRect(rr, Paint()..color = surface.withValues(alpha: alpha));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, r * 0.02)
          ..color = hairline,
      );
      canvas.restore();
    }

    card(-0.22, const Offset(-0.12, 0.02), 0.9);
    card(0.12, const Offset(0.08, -0.02), 1);

    // amber sparkles (the ف dot of the logo)
    void spark(Offset o, double s) {
      final path = Path();
      final x = c.dx + o.dx * r, y = c.dy + o.dy * r;
      final k = r * s;
      path
        ..moveTo(x, y - k)
        ..quadraticBezierTo(x, y, x + k, y)
        ..quadraticBezierTo(x, y, x, y + k)
        ..quadraticBezierTo(x, y, x - k, y)
        ..quadraticBezierTo(x, y, x, y - k)
        ..close();
      canvas.drawPath(path, Paint()..color = FhemtLogo.amber);
    }

    spark(const Offset(0.62, -0.58), 0.16);
    spark(const Offset(-0.7, -0.3), 0.09);
    spark(const Offset(0.7, 0.42), 0.07);
    canvas.drawCircle(
      Offset(c.dx - r * 0.55, c.dy + r * 0.62),
      r * 0.04,
      Paint()..color = accent.withValues(alpha: 0.5),
    );
  }

  @override
  bool shouldRepaint(EmptyArtPainter o) =>
      o.accent != accent ||
      o.surface != surface ||
      o.hairline != hairline ||
      o.dark != dark;
}
