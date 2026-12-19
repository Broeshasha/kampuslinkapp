import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/device/device_class.dart' show deviceLowEndProvider;
import '../../core/theme/palette.dart';
import '../../core/theme/tokens.dart';
import '../../data/video/video_models.dart';
import '../../data/video/video_policy.dart';
import '../../data/video/video_providers.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart' show showFSheet;
import 'video_player_pool.dart';
import 'video_strings.dart';
import 'video_surface.dart';

/// The route of "Practice this" for [v] (null = nothing to practise).
String? practiceRoute(VideoItem v) {
  if (v.skill == null && v.chapter == null) return null;
  return Uri(path: '/video/practice', queryParameters: {
    'm': '${v.moduleId}',
    's': ?v.skill,
    if (v.skill == null) 'ch': '${v.chapter}',
    'v': v.id,
  }).toString();
}

/// A vertical pager of videos. Low-RAM first: only the video on screen and
/// the next one have a player (pool, max 2); the 2nd-3rd next get only their
/// first seconds on disk, and only on Wi-Fi with a > 3 GB phone. A pause
/// offer after every 10 videos; after 23:00 a calm rest line.
class VideoFeedView extends ConsumerStatefulWidget {
  const VideoFeedView({
    super.key,
    required this.videos,
    required this.source,
    this.leading,
    this.netOverride,
    this.endPage = true,
  });

  /// A last page "you have seen them all" (Reels; not for one video).
  final bool endPage;

  final List<VideoItem> videos;
  final String source;

  /// Top-start buttons (close, avatar, the "Cards" chip).
  final Widget? leading;

  /// Tests: a fixed phone state (no native call).
  final VideoNetState? netOverride;

  @override
  ConsumerState<VideoFeedView> createState() => _VideoFeedViewState();
}

class _VideoFeedViewState extends ConsumerState<VideoFeedView> {
  final _pager = PageController();
  var _index = 0;
  var _plan = preloadPlan(VideoNetState.unknown);
  final _handles = <String, VideoHandle>{};
  var _watched = 0;
  var _breakAt = 0;
  DateTime? _shownAt;
  bool _breakOpen = false;

  VideoPlayerPool get _pool => ref.read(videoPoolProvider);

  @override
  void initState() {
    super.initState();
    _shownAt = DateTime.now();
    final fixed = widget.netOverride;
    if (fixed != null) {
      _plan = preloadPlan(fixed);
    } else {
      readVideoNet(online: ref.read(isOnlineProvider), lowRam: ref.read(deviceLowEndProvider)).then((s) {
        if (!mounted) return;
        _plan = preloadPlan(s);
        _sync();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  /// Players for the live slots, head files for the next ones, nothing else.
  void _sync() {
    if (!mounted) return;
    final lang = VideoStrings.of(context).lang;
    final slots = preloadSlots(_index, widget.videos.length, _plan);
    final live = <String>{};
    for (final i in slots.live) {
      final v = widget.videos[i];
      live.add(v.id);
      _handles[v.id] = _pool.handleFor(v, lite: _plan.lite, lang: lang);
    }
    _pool.keepOnly(live);
    _handles.removeWhere((id, _) => !live.contains(id));
    if (_plan.headBytes > 0) {
      final cache = ref.read(videoCacheProvider);
      for (final i in slots.heads) {
        unawaited(cache.prefetchHead(widget.videos[i].path(lite: _plan.lite), _plan.headBytes));
      }
    }
    setState(() {});
  }

  void _changed(int i) {
    final shown = _shownAt;
    if (shown != null && DateTime.now().difference(shown).inMilliseconds >= quickSkipMs) _watched++;
    _shownAt = DateTime.now();
    _index = i;
    _sync();
    if (offerBreakAfter(_watched) && _breakAt != _watched && !_breakOpen) {
      _breakAt = _watched;
      unawaited(_offerBreak());
    }
  }

  Future<void> _offerBreak() async {
    _breakOpen = true;
    final s = VideoStrings.of(context);
    final last = widget.videos[(_index - 1).clamp(0, widget.videos.length - 1)];
    final route = practiceRoute(last);
    setState(() {}); // pauses: the sheet is up
    final practise = await showFSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.breakTitle, key: const ValueKey('video-break'), style: FType.headline, textAlign: TextAlign.center),
              const SizedBox(height: KSpace.lg),
              if (route != null)
                FilledButton(
                  key: const ValueKey('video-break-practice'),
                  style: FhemtColors.mainButton(context.fc.brand, minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(s.practice5),
                ),
              TextButton(
                key: const ValueKey('video-break-continue'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(s.keepWatching),
              ),
            ],
          ),
        ),
      ),
    );
    _breakOpen = false;
    if (!mounted) return;
    setState(() {});
    if (practise == true && route != null) unawaited(context.push(route));
  }

  @override
  void dispose() {
    _pool.keepOnly(const {});
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = VideoStrings.of(context);
    final pad = MediaQuery.paddingOf(context);
    // paused when another tab / page / sheet is on top
    final visible = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true) && !_breakOpen;
    final rest = isRestTime(DateTime.now());
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          key: const ValueKey('video-feed'),
          controller: _pager,
          scrollDirection: Axis.vertical,
          itemCount: widget.videos.length + (widget.endPage ? 1 : 0),
          onPageChanged: (i) {
            if (i < widget.videos.length) {
              _changed(i);
            } else {
              _index = i;
              _sync();
            }
          },
          itemBuilder: (context, i) {
            if (i == widget.videos.length) {
              return ColoredBox(
                color: FhemtColors.dark.bg,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(KSpace.xl),
                    child: Text(s.allSeen,
                        key: const ValueKey('video-all-seen'),
                        textAlign: TextAlign.center,
                        style: FType.body.copyWith(color: FPalette.white)),
                  ),
                ),
              );
            }
            final v = widget.videos[i];
            final h = _handles[v.id];
            if (h == null) {
              return ColoredBox(
                color: FhemtColors.dark.bg,
                child: const Center(child: CircularProgressIndicator(color: FPalette.white)),
              );
            }
            final route = practiceRoute(v);
            return VideoSurface(
              key: ValueKey('video-${v.id}'),
              video: v,
              handle: h,
              active: visible && i == _index,
              source: widget.source,
              topInset: pad.top,
              onPractice: route == null ? null : () => context.push(route),
            );
          },
        ),
        if (widget.leading != null)
          PositionedDirectional(top: pad.top + KSpace.xs, start: KSpace.xs, child: widget.leading!),
        if (rest)
          PositionedDirectional(
            top: pad.top + 56,
            start: KSpace.lg,
            end: 64,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.sm),
                  child: Text(s.restLine,
                      key: const ValueKey('video-rest-line'),
                      style: FType.small.copyWith(color: FPalette.white)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
