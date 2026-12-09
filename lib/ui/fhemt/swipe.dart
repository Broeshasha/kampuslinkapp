import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../core/diag/frame_stats.dart' show SwipeFrames;
import '../../core/theme/tokens.dart';
import 'motion.dart' show FSpring;
import 'skeleton.dart' show SkeletonBlock;

/// Light, instant card swipes (founder 9 Dec: "swiping cards feels heavy,
/// make it like TikTok / Instagram"). One kit for every card pager: Reels,
/// the Home flash-card feed, case slides, episode cards.
///
/// What was heavy, and what this does instead:
/// - Flutter's page spring (stiffness 100) took ~0.6-0.9 s to settle:
///   [FSpring.swipe] settles in ~0.2 s, critically damped (no bounce), and
///   the fling speed is capped so it never overshoots the card.
/// - The first ~18 px of a drag were swallowed (drag start): the card now
///   follows the finger from where it touched ([DragStartBehavior.down]).
/// - The next card was built in the first frame of the swipe (no cache):
///   [SwipePager] keeps [FSwipe.ahead] cards built on each side, and a card
///   that enters that window DURING a swipe is built after it ([SwipeSlot]).
/// - Saving / syncing in onPageChanged (mid-swipe): [SwipePager.onSettled]
///   runs after the card has settled, outside the animation's frames.
abstract final class FSwipe {
  /// A release faster than this (logical px/s) turns the card in that
  /// direction, however short the drag (a flick).
  static const double flingVelocity = 200;

  /// Slower than this = the finger stopped (velocity 0).
  static const double minVelocity = 20;

  /// A slow drag (still moving) turns the card once past this share of it;
  /// a slow drag that stops before half the card springs back.
  static const double slowShare = 0.3;

  /// Cards kept built (text laid out, figures parsed) on each side.
  static const int ahead = 2;
}

/// The page a released card settles on, in pages ([page] = scroll offset
/// in pages, [velocity] in px/s, + = towards the next card).
double swipeTargetPage(double page, double velocity) {
  const eps = 1e-3;
  if (velocity >= FSwipe.flingVelocity) {
    return (page + eps).floorToDouble() + 1;
  }
  if (velocity <= -FSwipe.flingVelocity) {
    return (page - eps).ceilToDouble() - 1;
  }
  final base = page.floorToDouble();
  final frac = page - base;
  if (velocity > 0 && frac >= FSwipe.slowShare) return base + 1;
  if (velocity < 0 && 1 - frac >= FSwipe.slowShare && frac > eps) return base;
  return page.roundToDouble();
}

/// Page physics of the swipe kit (use with `pageSnapping: false`, as
/// [SwipePager] does): low fling threshold, snappy spring, no overshoot.
class FSwipePhysics extends ScrollPhysics {
  const FSwipePhysics({super.parent});

  @override
  FSwipePhysics applyTo(ScrollPhysics? ancestor) =>
      FSwipePhysics(parent: buildParent(ancestor));

  @override
  double get minFlingDistance => 2;

  @override
  double get minFlingVelocity => FSwipe.minVelocity;

  @override
  SpringDescription get spring => FSpring.swipe;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent) ||
        position.viewportDimension <= 0) {
      return super.createBallisticSimulation(position, velocity);
    }
    final extent = position.viewportDimension;
    final tolerance = toleranceFor(position);
    final target = (swipeTargetPage(position.pixels / extent, velocity) *
            extent)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final distance = target - position.pixels;
    if (distance.abs() < tolerance.distance) return null;
    // Critically damped spring: no overshoot while |v| <= omega * distance.
    // A finger moving away from the target is not fought: start from rest.
    final s = spring;
    final cap = math.sqrt(s.stiffness / s.mass) * distance.abs();
    final v = velocity.sign == distance.sign
        ? velocity.clamp(-cap, cap).toDouble()
        : 0.0;
    return ScrollSpringSimulation(
      s,
      position.pixels,
      target,
      v,
      tolerance: tolerance,
    );
  }
}

/// A [PageView] with the swipe kit: [FSwipePhysics], drag from the first
/// pixel, [FSwipe.ahead] cards built on each side, [onSettled] after the
/// card has settled (save / sync / analytics there, never in
/// [onPageChanged], which fires mid-swipe), and the founder's swipe frame
/// stats ([label]; /diag).
class SwipePager extends StatefulWidget {
  const SwipePager({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.itemBuilder,
    required this.label,
    this.pageViewKey,
    this.scrollDirection = Axis.horizontal,
    this.onPageChanged,
    this.onSettled,
  });

  final PageController controller;
  final int? itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;
  final String label;
  final Key? pageViewKey;
  final Axis scrollDirection;

  /// Mid-swipe (the page under the finger changed): keep it cheap.
  final ValueChanged<int>? onPageChanged;

  /// After the swipe, outside its frames: the page it settled on.
  final ValueChanged<int>? onSettled;

  @override
  State<SwipePager> createState() => _SwipePagerState();
}

class _SwipePagerState extends State<SwipePager> {
  late final ValueNotifier<int> _settled = ValueNotifier(
    widget.controller.initialPage,
  );
  bool _moving = false;
  int? _reported;
  Timer? _after;

  @override
  void dispose() {
    _after?.cancel();
    if (_moving) SwipeFrames.stop();
    _settled.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification) {
      _moving = true;
      _after?.cancel();
      SwipeFrames.start(widget.label);
    } else if (n is ScrollEndNotification) {
      _moving = false;
      SwipeFrames.stop();
      final m = n.metrics;
      final page = m is PageMetrics ? m.page?.round() : null;
      if (page == null) return false;
      // after this frame, in its own event: nothing heavy in the swipe
      _after?.cancel();
      _after = Timer(Duration.zero, () {
        if (!mounted || _moving) return;
        _settled.value = page;
        if (_reported != page) {
          _reported = page;
          widget.onSettled?.call(page);
        }
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: _onScroll,
    child: _SwipeScope(
      settled: _settled,
      child: PageView.builder(
        key: widget.pageViewKey,
        controller: widget.controller,
        scrollDirection: widget.scrollDirection,
        physics: const FSwipePhysics(),
        pageSnapping: false,
        dragStartBehavior: DragStartBehavior.down,
        allowImplicitScrolling: true,
        scrollCacheExtent: const ScrollCacheExtent.viewport(
          FSwipe.ahead + 0.0,
        ),
        itemCount: widget.itemCount,
        onPageChanged: widget.onPageChanged,
        itemBuilder: widget.itemBuilder,
      ),
    ),
  );
}

class _SwipeScope extends InheritedWidget {
  const _SwipeScope({required this.settled, required super.child});

  final ValueNotifier<int> settled;

  @override
  bool updateShouldNotify(_SwipeScope old) => old.settled != settled;
}

/// One card of a [SwipePager]. Built at once when it is within
/// [FSwipe.ahead] cards of the settled one (opening, and every card the
/// student can reach in one swipe); a card that comes into the build window
/// DURING a swipe shows a still card shape and is built right after the
/// swipe settles, so a swipe never pays for a card it will not show.
class SwipeSlot extends StatefulWidget {
  const SwipeSlot({
    super.key,
    required this.index,
    required this.builder,
    this.placeholder,
  });

  final int index;
  final WidgetBuilder builder;
  final Widget? placeholder;

  @override
  State<SwipeSlot> createState() => _SwipeSlotState();
}

class _SwipeSlotState extends State<SwipeSlot> {
  ValueNotifier<int>? _settled;
  bool _ready = false;

  bool _near(int settled) =>
      (widget.index - settled).abs() <= FSwipe.ahead;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.getInheritedWidgetOfExactType<_SwipeScope>()?.settled;
    if (s == _settled) return;
    _settled?.removeListener(_check);
    _settled = s;
    if (s == null) {
      _ready = true;
      return;
    }
    if (_near(s.value)) _ready = true;
    if (!_ready) s.addListener(_check);
  }

  void _check() {
    final s = _settled;
    if (_ready || s == null || !_near(s.value)) return;
    s.removeListener(_check);
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    _settled?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready
      ? widget.builder(context)
      : widget.placeholder ?? const SwipeCardShape();
}

/// The still card shape a [SwipeSlot] shows before it is built (cheap: one
/// rounded block, no shimmer, no text).
class SwipeCardShape extends StatelessWidget {
  const SwipeCardShape({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    key: ValueKey('swipe-card-shape'),
    padding: EdgeInsets.all(KSpace.lg),
    child: SkeletonBlock(height: double.infinity, radius: KRadius.sheet),
  );
}
