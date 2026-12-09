import 'dart:math' as math;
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

/// How much of a subject / brand colour goes into the top of Home and of a
/// subject page (colour pass 9 Dec: "tinted, not saturated", 5-12 %).
double washAlpha(FhemtColors fc) => fc.isDark ? 0.14 : 0.10;

/// The colour at the very top of a wash of [accent].
Color washTop(FhemtColors fc, Color accent) =>
    Color.alphaBlend(accent.withValues(alpha: washAlpha(fc)), fc.bg);

/// A long, eased fade from [top] into [bottom] (YouTube Music style): many
/// stops on a cosine curve (flat at both ends), so there is no edge and no
/// visible band where the tint ends. [end] = where (0..1) it reaches
/// [bottom]; below that the gradient stays [bottom].
LinearGradient easedFade(
  Color top,
  Color bottom, {
  double end = 1,
  int steps = 16,
}) {
  final stops = <double>[];
  final colors = <Color>[];
  for (var i = 0; i <= steps; i++) {
    final x = i / steps;
    stops.add(x * end);
    colors.add(Color.lerp(bottom, top, 0.5 + 0.5 * math.cos(math.pi * x))!);
  }
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: stops,
    colors: colors,
  );
}

/// Soft vertical wash of [accent] behind a screen (a subject page): the
/// colour fades smoothly into the page ([easedFade]). Lite: flat page
/// colour, no gradient.
class AccentWash extends StatelessWidget {
  const AccentWash({
    super.key,
    required this.accent,
    required this.child,
    this.end = 0.55,
  });

  final Color accent;
  final Widget child;

  /// Where (0..1 of the height) the wash has faded into the page.
  final double end;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    if (look.lite) return ColoredBox(color: fc.bg, child: child);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: look.d(FMotion.slow),
      builder: (context, a, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: easedFade(washTop(fc, a ?? accent), fc.bg, end: end),
        ),
        child: child,
      ),
      child: child,
    );
  }
}
