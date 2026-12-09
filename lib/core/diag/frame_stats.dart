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

/// Records the frames of one kind of gesture (a scroll, a card swipe):
/// [start] when it starts, [stop] when it ends; the engine reports timings
/// in batches (up to ~1 s late), so the callback stays on a little after
/// the end. Keeps the last [keep] results.
class FrameRecorder {
  FrameRecorder({this.keep = 5});

  final int keep;
  final _frames = <(double, double)>[];
  final history = <ScrollFrameStats>[];
  bool _listening = false;
  bool _active = false;
  Timer? _close;
  String _label = '';

  /// What each result in [history] was (same order), e.g. «reels».
  final labels = <String>[];

  ScrollFrameStats? get last => history.isEmpty ? null : history.last;

  void start([String label = '']) {
    _close?.cancel();
    _active = true;
    _label = label;
    if (_listening) return;
    _listening = true;
    _frames.clear();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_active) return;
    _active = false;
    _close?.cancel();
    _close = Timer(const Duration(milliseconds: 1200), _finish);
  }

  void _onTimings(List<FrameTiming> t) {
    for (final f in t) {
      _frames.add((
        f.buildDuration.inMicroseconds / 1000,
        f.rasterDuration.inMicroseconds / 1000,
      ));
    }
    if (_frames.length > 2000) _frames.removeRange(0, _frames.length - 2000);
  }

  void _finish() {
    if (_active) return;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _listening = false;
    final s = ScrollFrameStats.of(List.of(_frames), DateTime.now());
    _frames.clear();
    if (s == null || s.frames < 5) return;
    history.add(s);
    labels.add(_label);
    if (history.length > keep) {
      history.removeAt(0);
      labels.removeAt(0);
    }
  }

  /// One line per result, oldest first («label: stats»).
  List<String> lines() => [
    for (var i = 0; i < history.length; i++)
      labels[i].isEmpty ? history[i].line() : '${labels[i]} ${history[i].line()}',
  ];
}

/// Home scroll frame times (founder diagnostics, Home v2 part 3). Only
/// recorded for the founder account or a debug build (Home decides).
abstract final class HomeScrollFrames {
  static final _r = FrameRecorder();
  static List<ScrollFrameStats> get history => _r.history;
  static ScrollFrameStats? get last => _r.last;
  static void start() => _r.start();
  static void stop() => _r.stop();
}

/// Card swipe frame times (founder 9 Dec: "swiping feels heavy"): the last
/// 5 swipes of Reels, flash cards, episode cards. Off unless [enabled]
/// (the app turns it on for the founder account or a debug build).
abstract final class SwipeFrames {
  static bool enabled = false;
  static final _r = FrameRecorder();
  static List<ScrollFrameStats> get history => _r.history;
  static List<String> lines() => _r.lines();

  /// A swipe started on [label] («reels», «home cards», «episode»...).
  static void start(String label) {
    if (enabled) _r.start(label);
  }

  static void stop() => _r.stop();
}
