import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'tokens.dart';

/// How rich the look can be on this phone (DESIGN_SPEC 7).
/// [lite]: no blur, no glow, still shimmer, fewer particles.
/// [reduceMotion]: Android "remove animations" or the in-app switch.
class FhemtLook extends InheritedWidget {
  const FhemtLook({
    super.key,
    this.lite = false,
    this.forceReduceMotion = false,
    required super.child,
  });

  final bool lite;
  final bool forceReduceMotion;

  static FhemtLookData of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<FhemtLook>();
    final reduce =
        (w?.forceReduceMotion ?? false) ||
        MediaQuery.maybeDisableAnimationsOf(context) == true;
    final lite = (w?.lite ?? false) || FhemtDeviceLite.of(context);
    return FhemtLookData(lite: lite, reduceMotion: reduce);
  }

  @override
  bool updateShouldNotify(FhemtLook old) =>
      old.lite != lite || old.forceReduceMotion != forceReduceMotion;
}

/// The app-wide lite decision (weak phone, server switch or the student's
/// choice: liteLookProvider), set once at the app root. Every FhemtLook
/// below is lite when this is on, even one that does not ask for it.
class FhemtDeviceLite extends InheritedWidget {
  const FhemtDeviceLite({super.key, required this.lite, required super.child});

  final bool lite;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FhemtDeviceLite>()?.lite ??
      false;

  @override
  bool updateShouldNotify(FhemtDeviceLite old) => old.lite != lite;
}

@immutable
class FhemtLookData {
  const FhemtLookData({required this.lite, required this.reduceMotion});

  final bool lite;
  final bool reduceMotion;

  /// [d] or zero when reduce motion is on.
  Duration d(Duration d) => reduceMotion ? Duration.zero : d;

  bool get blur => !lite;
  bool get glow => !lite;
  bool get animate => !reduceMotion;
}

/// Frosted glass, or a solid surface in lite mode.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = KRadius.sheet,
    this.shadows,
  });

  final Widget child;
  final double radius;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final r = BorderRadius.circular(radius);
    final solid = DecoratedBox(
      decoration: BoxDecoration(
        color: look.blur
            ? fc.surfaceRaised.withValues(alpha: 0.72)
            : fc.surfaceRaised.withValues(alpha: 0.97),
        borderRadius: r,
        border: Border.all(color: fc.hairline.withValues(alpha: 0.6)),
      ),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: shadows ?? FElev.float(fc),
      ),
      child: ClipRRect(
        borderRadius: r,
        child: look.blur
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: solid,
              )
            : solid,
      ),
    );
  }
}

/// Soft vertical wash of [accent] behind a screen (adaptive colour).
class AccentWash extends StatelessWidget {
  const AccentWash({super.key, required this.accent, required this.child});

  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: look.d(FMotion.slow),
      builder: (context, a, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.45],
            colors: [
              Color.alphaBlend(
                (a ?? accent).withValues(alpha: fc.isDark ? 0.22 : 0.14),
                fc.bg,
              ),
              fc.bg,
            ],
          ),
        ),
        child: child,
      ),
      child: child,
    );
  }
}
