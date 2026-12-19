import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/logging/logger.dart';
import '../../data/video/video_cache.dart';
import '../../data/video/video_models.dart';
import '../../data/video/video_policy.dart';
import '../../data/video/video_providers.dart' show VideoFetch, videoCacheProvider, videoFetchProvider;

typedef VideoControllerFactory = VideoPlayerController Function(Uri url, Future<ClosedCaptionFile>? captions);

VideoPlayerController defaultVideoController(Uri url, Future<ClosedCaptionFile>? captions) =>
    VideoPlayerController.networkUrl(
      url,
      closedCaptionFile: captions,
      // muted autoplay must never stop the student's own music
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );

/// One player instance in the pool. [controller] completes with the
/// initialized controller, or null when it cannot play (or was disposed first).
class VideoHandle {
  VideoHandle(this.id, this.controller);

  final String id;
  final Future<VideoPlayerController?> controller;
  bool _disposed = false;
  bool get disposed => _disposed;

  /// The controller now, when it is ready and not disposed.
  VideoPlayerController? now;

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    final c = now;
    now = null;
    if (c != null) {
      unawaited(c.dispose());
    } else {
      unawaited(controller.then((c) => c?.dispose()));
    }
  }
}

/// Low-RAM first: at most [maxLivePlayers] player instances in the whole app
/// (the video on screen + the next one). Asking for a third one disposes the
/// oldest one that is not kept.
class VideoPlayerPool {
  VideoPlayerPool({
    required VideoCache cache,
    required VideoFetch fetch,
    VideoControllerFactory? factory,
  }) : _cache = cache,
       _fetch = fetch,
       _factory = factory ?? defaultVideoController;

  final VideoCache _cache;
  final VideoFetch _fetch;
  final VideoControllerFactory _factory;

  final _slots = <String, ({VideoHandle h, int at})>{};
  var _clock = 0;
  var _keep = <String>{};

  int get liveCount => _slots.length;
  Iterable<String> get liveIds => _slots.keys;

  /// The handle of [v] (created and started now when it is not live).
  VideoHandle handleFor(VideoItem v, {required bool lite, required String lang}) {
    final old = _slots[v.id];
    if (old != null && !old.h.disposed) {
      _slots[v.id] = (h: old.h, at: ++_clock);
      return old.h;
    }
    while (_slots.length >= maxLivePlayers) {
      final order = _slots.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
      final victim = order.firstWhere((e) => !_keep.contains(e.key), orElse: () => order.first);
      _dispose(victim.key);
    }
    late final VideoHandle h;
    final cc = v.captionPath(lang);
    Future<VideoPlayerController?> start() async {
      VideoPlayerController? c;
      try {
        final url = await _cache.urlFor(v.path(lite: lite));
        if (h.disposed) return null;
        c = _factory(url, cc == null ? null : _captions(cc));
        await c.initialize();
        if (h.disposed) {
          unawaited(c.dispose());
          return null;
        }
        h.now = c;
        return c;
      } catch (e) {
        appLog.warn('video ${v.id}: $e');
        if (c != null) unawaited(c.dispose());
        return null;
      }
    }

    h = VideoHandle(v.id, Future(start));
    _slots[v.id] = (h: h, at: ++_clock);
    return h;
  }

  Future<ClosedCaptionFile> _captions(String path) async {
    try {
      final r = await _fetch(path);
      return WebVTTCaptionFile(r.status == 200 ? r.body : 'WEBVTT\n');
    } catch (_) {
      return WebVTTCaptionFile('WEBVTT\n');
    }
  }

  /// Keep only [ids] (the feed's live slots); dispose every other player.
  void keepOnly(Set<String> ids) {
    _keep = ids;
    for (final id in [..._slots.keys]) {
      if (!ids.contains(id)) _dispose(id);
    }
  }

  void release(String id) => _dispose(id);

  void _dispose(String id) => _slots.remove(id)?.h._dispose();

  void disposeAll() {
    _keep = {};
    for (final id in [..._slots.keys]) {
      _dispose(id);
    }
  }
}

/// Tests replace the factory (no platform player in widget tests).
final videoControllerFactoryProvider = Provider<VideoControllerFactory>((ref) => defaultVideoController);

/// The one pool of the app (every screen shares the 2-player limit).
final videoPoolProvider = Provider<VideoPlayerPool>((ref) {
  final pool = VideoPlayerPool(
    cache: ref.watch(videoCacheProvider),
    fetch: ref.watch(videoFetchProvider),
    factory: ref.watch(videoControllerFactoryProvider),
  );
  ref.onDispose(pool.disposeAll);
  return pool;
});
