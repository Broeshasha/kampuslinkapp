import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../core/theme/tokens.dart';
import 'haptics.dart';
import 'look.dart';
import 'tokens.dart';

/// The motion kit of the premium feel (brief E). Every moving thing of the
/// new look takes its numbers from here, and every one of them goes still
/// with Android "remove animations" (FhemtLook.reduceMotion). Lite phones
/// keep these (transforms and fades are cheap); only blur / glow go.
abstract final class FSpring {
  /// A pressed button / tile shrinks to this (and springs back).
  static const double pressScale = 0.96;

  /// Press-in time (quick, no bounce).
  static const pressIn = Duration(milliseconds: 90);

  /// Release: a soft spring, one small overshoot (damping ratio ~0.5).
  static const release = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 22,
  );

  /// Implicit "spring" for one-shot pops (icons lighting up, badges).
  static const pop = Curves.easeOutBack;
  static const popTime = Duration(milliseconds: 420);

  /// Staggered list entrance: each item [staggerStep] after the one above,
  /// only the first [staggerMax] items (the rest are below the fold).
  /// polish 10: the one motion style (KMotion): 280 ms, first 4 items.
  static const enter = KMotion.pageIn;
  static const staggerStep = KMotion.stagger;
  static const staggerMax = KMotion.staggerCount;
  static const double enterLift = 14;

  /// A tile opening into its screen.
  static const expand = Duration(milliseconds: 380);
  static const expandBack = Duration(milliseconds: 300);
  static const expandCurve = Curves.easeOutCubic;

  /// A swiped card settling on its page (Reels, flash cards, episode
  /// cards): critically damped (no bounce-back), ~0.2 s (Flutter's
  /// default page spring: stiffness 100, ~0.6-0.9 s). See swipe.dart.
  static final swipe = SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 450,
  );
}

/// Android stretch overscroll (Android 12 style) on every list of the app,
/// whatever the page's theme says. Physics stay Android's own clamping
/// scroll (the stretch needs it).
class FhemtScrollBehavior extends MaterialScrollBehavior {
  const FhemtScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.android || TargetPlatform.fuchsia:
        return StretchingOverscrollIndicator(
          axisDirection: details.direction,
          clipBehavior: details.decorationClipBehavior ?? Clip.hardEdge,
          child: child,
        );
      default:
        return super.buildOverscrollIndicator(context, child, details);
    }
  }
}

/// Where the last [Pressable] tap happened (global rect), for a tile that
/// opens its screen with [FhemtExpandRoute]. Kept for 1 s.
abstract final class PressOrigin {
  static Rect? _rect;
  static DateTime? _at;

  static void record(Rect r) {
    _rect = r;
    _at = DateTime.now();
  }

  /// The last tap's rect if it is fresh, then forgotten.
  static Rect? take() {
    final r = _rect, at = _at;
    _rect = null;
    _at = null;
    if (r == null || at == null) return null;
    return DateTime.now().difference(at) < const Duration(seconds: 1)
        ? r
        : null;
  }
}

/// The one press feel of the app: shrinks to 0.96 while pressed, springs
/// back on release, light haptic on tap (Settings "Vibration" can turn it
/// off). Two ways to use it:
/// - with [onTap]: Pressable is the button (Semantics button, >= 48 dp is
///   the caller's size);
/// - without [onTap]: it only adds the feel around a child that is
///   already a button (FilledButton, InkWell...); pass [enabled] = false
///   when that button is disabled.
/// Disabled: no shrink, no haptic, and (with [onTap] = null and
/// [enabled] = false) the child at 45 % opacity.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.haptic = true,
    this.scale = FSpring.pressScale,
    this.dimWhenDisabled = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool haptic;
  final double scale;

  /// Draw the disabled state (for a Pressable that is the button itself).
  final bool dimWhenDisabled;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );
  Offset? _down;
  bool _pressed = false;

  bool get _enabled => widget.enabled;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool get _animate => FhemtLook.of(context).animate;

  void _pressIn(PointerDownEvent e) {
    if (!_enabled) return;
    _down = e.position;
    _pressed = true;
    if (_animate) {
      _c.animateTo(
        widget.scale,
        duration: FSpring.pressIn,
        curve: Curves.easeOut,
      );
    }
  }

  void _release({required bool tapped}) {
    if (!_pressed) return;
    _pressed = false;
    _down = null;
    if (tapped && widget.onTap == null) {
      // wrapped button: its own onPressed runs; we add the haptic and
      // remember where it was (a screen may grow out of it)
      _recordOrigin();
      if (widget.haptic) Haptics.light();
    }
    if (_animate) {
      _c.animateWith(SpringSimulation(FSpring.release, _c.value, 1, 0));
    } else {
      _c.value = 1;
    }
  }

  void _move(PointerMoveEvent e) {
    final d = _down;
    if (d != null && (e.position - d).distance > kTouchSlop) {
      // the finger is scrolling, not pressing
      _release(tapped: false);
    }
  }

  void _recordOrigin() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && box.attached) {
      PressOrigin.record(box.localToGlobal(Offset.zero) & box.size);
    }
  }

  void _tap() {
    _recordOrigin();
    if (widget.haptic) Haptics.light();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = AnimatedBuilder(
      animation: _c,
      builder: (context, child) =>
          Transform.scale(scale: _c.value, child: child),
      child: widget.child,
    );
    if (widget.onTap != null || widget.onLongPress != null) {
      child = Semantics(
        button: true,
        enabled: _enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _enabled && widget.onTap != null ? _tap : null,
          onLongPress: _enabled ? widget.onLongPress : null,
          child: child,
        ),
      );
    }
    if (!_enabled && widget.dimWhenDisabled) {
      child = Opacity(opacity: 0.45, child: child);
    }
    return Listener(
      onPointerDown: _pressIn,
      onPointerMove: _move,
      onPointerUp: (_) => _release(tapped: true),
      onPointerCancel: (_) => _release(tapped: false),
      child: child,
    );
  }
}

/// A list item that fades + lifts in [index] x 45 ms after the one above
/// (first screen only). Still when [play] is false or reduce motion is on.
class StaggeredEntrance extends StatelessWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.play = true,
  });

  final int index;
  final Widget child;
  final bool play;

  @override
  Widget build(BuildContext context) {
    if (!play || index >= FSpring.staggerMax) return child;
    final look = FhemtLook.of(context);
    if (!look.animate) return child;
    // lite (polish 10): fades only
    final lift = look.lite ? 0.0 : FSpring.enterLift;
    final delay = FSpring.staggerStep * index;
    final total = FSpring.enter + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: FMotion.curveIn),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * lift),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A screen that grows out of the tile that opened it (brief E "tile
/// expands into its screen"). Works across navigators (it only needs the
/// tile's rect: [PressOrigin.take]). No rect or reduce motion: a fade.
class FhemtExpandRoute<T> extends PageRouteBuilder<T> {
  FhemtExpandRoute({
    required WidgetBuilder builder,
    Rect? origin,
    super.settings,
  }) : super(
         transitionDuration: FSpring.expand,
         reverseTransitionDuration: FSpring.expandBack,
         pageBuilder: (context, _, _) => builder(context),
         transitionsBuilder: (context, animation, _, child) {
           // lite (polish 10): a fade, like reduce motion
           final look = FhemtLook.of(context);
           final reduce = !look.animate || look.lite;
           final fade = CurvedAnimation(
             parent: animation,
             curve: const Interval(0, 0.5, curve: Curves.easeOut),
           );
           if (origin == null || reduce) {
             return FadeTransition(opacity: fade, child: child);
           }
           final grow = CurvedAnimation(
             parent: animation,
             curve: FSpring.expandCurve,
             reverseCurve: Curves.easeInCubic,
           );
           return AnimatedBuilder(
             animation: grow,
             child: child,
             builder: (context, child) {
               final size = MediaQuery.sizeOf(context);
               final full = Offset.zero & size;
               final r = Rect.lerp(origin, full, grow.value)!;
               final radius = (1 - grow.value) * KRadius.card;
               return ClipRRect(
                 clipper: _RectClipper(r, radius),
                 child: Opacity(opacity: fade.value, child: child),
               );
             },
           );
         },
       );
}

class _RectClipper extends CustomClipper<RRect> {
  _RectClipper(this.rect, this.radius);
  final Rect rect;
  final double radius;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  bool shouldReclip(_RectClipper old) =>
      old.rect != rect || old.radius != radius;
}

/// A wrong answer: one short sideways shake (colour pass 9 Dec: soft coral
/// + a shake, never an alarm red). Plays once when [active] turns on (also
/// when it is built already on); still with reduce motion. Cheap (a
/// transform): kept in lite mode.
class WrongShake extends StatefulWidget {
  const WrongShake({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  /// Shake length and size (small: calm, not alarming).
  static const time = Duration(milliseconds: 360);
  static const double dx = 6;

  @override
  State<WrongShake> createState() => _WrongShakeState();
}

class _WrongShakeState extends State<WrongShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: WrongShake.time,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.active && !_c.isAnimating && _c.value == 0) _play();
  }

  @override
  void didUpdateWidget(WrongShake old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _play();
  }

  void _play() {
    if (!FhemtLook.of(context).animate) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) {
      final t = _c.value;
      // 3 swings that fade out; 0 at rest
      final x = t == 0 || t == 1
          ? 0.0
          : math.sin(t * math.pi * 6) * WrongShake.dx * (1 - t);
      return Transform.translate(offset: Offset(x, 0), child: child);
    },
  );
}

/// The calm "live" sign: a small dot that breathes (fades 100 % -> 35 %),
/// still with reduce motion and in lite mode. Night Battle card, lobby and
/// live board use it instead of a banner or a red border.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: FMotion.pulse,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final look = FhemtLook.of(context);
    if (look.animate && !look.lite && TickerMode.valuesOf(context).enabled) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.35).animate(_c),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    ),
  );
}

/// polish 10: the one page transition. Fade + 8 % slide (from the reading
/// side, so it follows RTL), seen as 280 ms in / 220 ms out inside the
/// route's 300 ms, easeOutCubic / easeInCubic. Lite: fade only. Reduce
/// motion: the route's own duration still runs, but nothing moves.
class FhemtPageTransitionsBuilder extends PageTransitionsBuilder {
  const FhemtPageTransitionsBuilder();

  static const _route = 300;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final look = FhemtLook.of(context);
    if (look.reduceMotion) return child;
    final a = CurvedAnimation(
      parent: animation,
      curve: Interval(0, KMotion.pageIn.inMilliseconds / _route, curve: KMotion.curveIn),
      reverseCurve: Interval(
        1 - KMotion.pageOut.inMilliseconds / _route,
        1,
        curve: KMotion.curveOut,
      ),
    );
    final faded = FadeTransition(opacity: a, child: child);
    if (look.lite) return faded;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SlideTransition(
      position: Tween(
        begin: Offset(rtl ? -KMotion.slide : KMotion.slide, 0),
        end: Offset.zero,
      ).animate(a),
      child: faded,
    );
  }
}

/// The app's page transitions on every platform.
const fhemtPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: FhemtPageTransitionsBuilder(),
    TargetPlatform.iOS: FhemtPageTransitionsBuilder(),
    TargetPlatform.fuchsia: FhemtPageTransitionsBuilder(),
    TargetPlatform.linux: FhemtPageTransitionsBuilder(),
    TargetPlatform.macOS: FhemtPageTransitionsBuilder(),
    TargetPlatform.windows: FhemtPageTransitionsBuilder(),
  },
);
