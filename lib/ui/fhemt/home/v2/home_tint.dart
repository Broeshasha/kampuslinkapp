import 'package:flutter/material.dart';

import '../../look.dart';
import '../../tokens.dart';

/// How strong the subject colour is at the very top (colour pass 9 Dec:
/// calm, 5-12 %). The theme's text stays AA (>= 4.5:1) on it for every
/// subject, light and dark (test/features/home_v2_shelves_test.dart).
double homeTintAlpha(FhemtColors fc) => washAlpha(fc);

/// The colour at the very top of Home for [accent] (subject or brand).
Color homeTintTop(FhemtColors fc, Color accent) => washTop(fc, accent);

/// Top of Home (bar + chips + hero) tinted with today's main subject, like
/// YouTube Music: the colour fades smoothly into the page ([easedFade]: many
/// eased stops, no hard edge, no band). The colour animates when the hero or
/// the chip changes. Full look adds a very soft round glow (a gradient, never
/// a blur). Lite: flat page colour, no gradient.
class HomeTint extends StatelessWidget {
  const HomeTint({super.key, required this.accent, required this.child});

  /// The subject colour (context.fc.subject(s)) or the brand colour.
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    if (look.lite) {
      return ColoredBox(
        key: const ValueKey('home-tint'),
        color: fc.bg,
        child: child,
      );
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: look.d(FMotion.slow),
      curve: FMotion.curveIn,
      builder: (context, a, child) {
        final c = a ?? accent;
        return DecoratedBox(
          key: const ValueKey('home-tint'),
          decoration: BoxDecoration(
            gradient: easedFade(homeTintTop(fc, c), fc.bg),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const AlignmentDirectional(
                  0.9,
                  -1,
                ).resolve(Directionality.of(context)),
                radius: 1.1,
                colors: [
                  c.withValues(alpha: homeGlowAlpha(fc)),
                  c.withValues(alpha: 0),
                ],
              ),
            ),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Strength of the soft round glow at the top corner (full look only).
double homeGlowAlpha(FhemtColors fc) => fc.isDark ? 0.08 : 0.05;
