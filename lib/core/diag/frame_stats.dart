import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Frame times of one scroll (founder diagnostics, Home v2 part 3): the
/// phone's own numbers (FrameTiming from the engine: UI thread build and
/// GPU-thread raster per frame). Only recorded for the founder account or
/// a debug build (the Home page decides), only while Home scrolls.
class ScrollFrameStats {
  const ScrollFrameStats({
    required this.frames,
    required this.buildAvg,
    required this.buildP90,
    required this.buildMax,
    required this.rasterAvg,
    required this.rasterP90,
    required this.rasterMax,
    required this.slow,
    required this.at,
  });

  /// Frames measured.
  final int frames;

  /// Milliseconds.
  final double buildAvg, buildP90, buildMax, rasterAvg, rasterP90, rasterMax;

  /// Frames over the 16.7 ms budget of 60 fps (build or raster).
  final int slow;
  final DateTime at;

  /// From (build ms, raster ms) pairs; null when there are none.
  static ScrollFrameStats? of(List<(double, double)> f, DateTime at) {
    if (f.isEmpty) return null;
    double avg(List<double> v) => v.reduce((a, b) => a + b) / v.length;
    double p90(List<double> v) => v[((v.length - 1) * 0.9).round()];
    final b = [for (final x in f) x.$1]..sort();
    final r = [for (final x in f) x.$2]..sort();
    return ScrollFrameStats(
      frames: f.length,
      buildAvg: avg(b),
      buildP90: p90(b),
      buildMax: b.last,
      rasterAvg: avg(r),
      rasterP90: p90(r),
      rasterMax: r.last,
      slow: f.where((x) => x.$1 > 16.7 || x.$2 > 16.7).length,
      at: at,
    );
  }

  String line() {
    String ms(double v) => v.toStringAsFixed(1);
    final t = at.toIso8601String().substring(11, 19);
    return '$t: $frames frames; build avg ${ms(buildAvg)} / p90 '
        '${ms(buildP90)} / max ${ms(buildMax)} ms; raster avg '
        '${ms(rasterAvg)} / p90 ${ms(rasterP90)} / max ${ms(rasterMax)} ms; '
        'over 16.7 ms: $slow';
  }
}

/// Records the frames of Home scrolls. [start] on scroll start, [stop] on
/// scroll end; the engine reports timings in batches (up to ~1 s late), so
/// the callback stays on a little after the end.
abstract final class HomeScrollFrames {
  static final _frames = <(double, double)>[];
  static final history = <ScrollFrameStats>[];
  static bool _listening = false;
  static bool _scrolling = false;
  static Timer? _close;

  static ScrollFrameStats? get last => history.isEmpty ? null : history.last;

  static void start() {
    _close?.cancel();
    _scrolling = true;
    if (_listening) return;
    _listening = true;
    _frames.clear();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void stop() {
    if (!_scrolling) return;
    _scrolling = false;
    _close?.cancel();
    _close = Timer(const Duration(milliseconds: 1200), _finish);
  }

  static void _onTimings(List<FrameTiming> t) {
    for (final f in t) {
      _frames.add((
        f.buildDuration.inMicroseconds / 1000,
        f.rasterDuration.inMicroseconds / 1000,
      ));
    }
    if (_frames.length > 2000) _frames.removeRange(0, _frames.length - 2000);
  }

  static void _finish() {
    if (_scrolling) return;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _listening = false;
    final s = ScrollFrameStats.of(List.of(_frames), DateTime.now());
    _frames.clear();
    if (s == null || s.frames < 5) return;
    history.add(s);
    if (history.length > 5) history.removeAt(0);
  }
}
