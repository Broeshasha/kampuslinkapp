import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fhemt_logo.dart';
import 'fhemt_strings.dart';
import 'haptics.dart';
import 'look.dart';
import 'tokens.dart';

/// Pull-to-refresh of the new Home (brief E): pull down at the top, the ف
/// mark comes down with the finger, turns and grows; past the line a tick
/// of haptic; let go and it stays with an amber sparkle ring turning until
/// [onRefresh] ends. Replaces Material's RefreshIndicator on Home only.
/// Reduce motion: the ring stands still. Lite: same (no blur used).
class FhemtRefresh extends StatefulWidget {
  const FhemtRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.trigger = 88,
    this.topInset,
  });

  final Future<void> Function() onRefresh;

  /// A vertical scroll view (Home's CustomScrollView).
  final Widget child;

  /// Pull distance (dp, after resistance) that starts the refresh.
  final double trigger;

  /// Where the mark rests; null = the status bar height + 8.
  final double? topInset;

  @override
  State<FhemtRefresh> createState() => FhemtRefreshState();
}

class FhemtRefreshState extends State<FhemtRefresh>
    with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onSnap);

  double _pull = 0;
  double _snapFrom = 0, _snapTo = 0;
  bool _dragging = false;
  bool _armed = false;
  bool _refreshing = false;

  /// For tests: a refresh is running.
  bool get refreshing => _refreshing;

  @override
  void dispose() {
    _spin.dispose();
    _snap.dispose();
    super.dispose();
  }

  void _onSnap() {
    final t = Curves.easeOut.transform(_snap.value);
    setState(() => _pull = _snapFrom + (_snapTo - _snapFrom) * t);
  }

  void _snapToValue(double v) {
    _snapFrom = _pull;
    _snapTo = v;
    _snap.forward(from: 0);
  }

  void _setPull(double raw) {
    final v = raw.clamp(0.0, widget.trigger * 1.6);
    if (v == _pull) return;
    final armed = v >= widget.trigger;
    if (armed && !_armed) Haptics.selection();
    _armed = armed;
    setState(() => _pull = v);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (_refreshing) return false;
    if (n is ScrollStartNotification) {
      _dragging = n.dragDetails != null && n.metrics.extentBefore == 0;
      if (_dragging) _snap.stop();
    } else if (n is OverscrollNotification) {
      if (_dragging && n.dragDetails != null && n.overscroll < 0) {
        // resistance: the mark moves at half the finger's speed
        _setPull(_pull - n.overscroll * 0.5);
      }
    } else if (n is ScrollUpdateNotification) {
      if (_dragging && _pull > 0 && (n.scrollDelta ?? 0) > 0) {
        _setPull(_pull - n.scrollDelta! * 0.5);
      }
      if (n.dragDetails == null && _dragging && _pull > 0) _release();
    } else if (n is ScrollEndNotification) {
      if (_dragging) _release();
    }
    return false;
  }

  bool _onIndicator(OverscrollIndicatorNotification n) {
    // no stretch while pulling the mark down
    if (n.depth == 0 && n.leading && (_dragging || _pull > 0)) {
      n.disallowIndicator();
    }
    return false;
  }

  void _release() {
    _dragging = false;
    if (_pull >= widget.trigger) {
      unawaited(refresh());
    } else {
      _armed = false;
      _snapToValue(0);
    }
  }

  /// Runs [FhemtRefresh.onRefresh] with the mark showing (also for tests
  /// and a "refresh" button).
  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    _armed = false;
    _snapToValue(widget.trigger * 0.75);
    if (mounted && FhemtLook.of(context).animate) {
      unawaited(_spin.repeat());
    }
    try {
      await widget.onRefresh();
    } catch (_) {
      // the page shows its own error state
    } finally {
      _refreshing = false;
      _spin.stop();
      if (mounted) _snapToValue(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = widget.topInset ?? MediaQuery.paddingOf(context).top + 8;
    final t = (_pull / widget.trigger).clamp(0.0, 1.0);
    return NotificationListener<OverscrollIndicatorNotification>(
      onNotification: _onIndicator,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            widget.child,
            if (_pull > 0.5 || _refreshing)
              Positioned(
                top: top + _pull - 48,
                left: 0,
                right: 0,
                child: Center(
                  child: _RefreshMark(
                    key: const ValueKey('fhemt-refresh-indicator'),
                    progress: t,
                    spin: _spin,
                    refreshing: _refreshing,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RefreshMark extends StatelessWidget {
  const _RefreshMark({
    super.key,
    required this.progress,
    required this.spin,
    required this.refreshing,
  });

  final double progress;
  final Animation<double> spin;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Semantics(
      liveRegion: refreshing,
      label: refreshing ? s.refreshing : null,
      child: Opacity(
        opacity: (0.3 + progress * 0.7).clamp(0.0, 1.0),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: fc.surfaceRaised,
            shape: BoxShape.circle,
            boxShadow: FElev.float(fc),
          ),
          child: AnimatedBuilder(
            animation: spin,
            builder: (context, _) => CustomPaint(
              painter: _SparkleRing(
                // pulling: the ring fills; refreshing: a turning arc
                sweep: refreshing ? 0.28 : progress,
                turn: refreshing ? spin.value : 0,
                track: fc.hairline,
              ),
              child: Center(
                child: Transform.rotate(
                  angle: refreshing ? 0 : (1 - progress) * -math.pi / 2,
                  child: Transform.scale(
                    scale: 0.7 + 0.3 * progress,
                    child: const FhemtLogo(size: 28, semanticLabel: ''),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Amber arc around the mark, with a sparkle at its head.
class _SparkleRing extends CustomPainter {
  _SparkleRing({required this.sweep, required this.turn, required this.track});
  final double sweep, turn;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(3);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, p..color = track);
    if (sweep <= 0) return;
    final start = -math.pi / 2 + turn * math.pi * 2;
    final angle = math.pi * 2 * sweep;
    canvas.drawArc(rect, start, angle, false, p..color = FhemtLogo.amber);
    // sparkle at the head of the arc
    final head = rect.center +
        Offset(math.cos(start + angle), math.sin(start + angle)) *
            (rect.width / 2);
    canvas.drawCircle(head, 3.2, Paint()..color = FhemtLogo.amber);
  }

  @override
  bool shouldRepaint(_SparkleRing o) =>
      o.sweep != sweep || o.turn != turn || o.track != track;
}
