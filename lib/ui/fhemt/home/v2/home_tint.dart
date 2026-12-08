import 'package:flutter/material.dart';

import '../../look.dart';
import '../../tokens.dart';

/// How strong the subject colour is at the very top (brief C). Low enough
/// that the theme's text stays AA (>= 4.5:1) on it for every subject, in
/// light and dark (test/features/home_v2_test.dart checks all of them).
double homeTintAlpha(FhemtColors fc) => fc.isDark ? 0.22 : 0.14;

/// The colour at the very top of Home for [subject] (null = brand).
Color homeTintTop(FhemtColors fc, Color accent) =>
    Color.alphaBlend(accent.withValues(alpha: homeTintAlpha(fc)), fc.bg);

/// Top of Home (bar + chips + hero) tinted with today's main subject: a soft
/// vertical fade into the page background (eased stops, no hard edge). The
/// colour animates when the hero or the chip changes. Lite: the same flat
/// fade only; full look adds a soft round glow (a gradient, never a blur).
class HomeTint extends StatelessWidget {
  const HomeTint({super.key, required this.accent, required this.child});

  /// The subject colour (context.fc.subject(s)) or the brand colour.
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: look.d(FMotion.slow),
      curve: FMotion.curveIn,
      builder: (context, a, child) {
        final c = a ?? accent;
        final top = homeTintTop(fc, c);
        // eased fade: many stops so the end of the tint is invisible
        final stops = <double>[0, 0.35, 0.6, 0.8, 1];
        final colors = [
          for (final t in const [1.0, 0.82, 0.5, 0.18, 0.0])
            Color.lerp(fc.bg, top, t)!,
        ];
        return DecoratedBox(
          key: const ValueKey('home-tint'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: stops,
              colors: colors,
            ),
          ),
          child: look.lite
              ? child
              : DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const AlignmentDirectional(0.9, -1).resolve(
                        Directionality.of(context),
                      ),
                      radius: 1.1,
                      colors: [
                        c.withValues(alpha: fc.isDark ? 0.14 : 0.08),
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
