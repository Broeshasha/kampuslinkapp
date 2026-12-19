import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/palette.dart';
import '../../core/theme/tokens.dart';
import '../../data/video/video_models.dart';
import '../../data/video/video_policy.dart';
import '../../data/video/video_providers.dart';
import '../../ui/fhemt/tokens.dart';
import 'video_player_pool.dart';
import 'video_strings.dart';

/// One video, full size: plays only while [active], muted until the student
/// unmutes (speaker icon or volume-up), captions on, speed 1x / 1.25x,
/// "Watch again" at the end, "Practice this" under it. Events go to the
/// history (+ kl-brain when the brain is on). The player belongs to the pool.
class VideoSurface extends ConsumerStatefulWidget {
  const VideoSurface({
    super.key,
    required this.video,
    required this.handle,
    required this.active,
    required this.source,
    this.onPractice,
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final VideoItem video;
  final VideoHandle handle;
  final bool active;
  final String source;
  final VoidCallback? onPractice;
  final double topInset;
  final double bottomInset;

  @override
  ConsumerState<VideoSurface> createState() => _VideoSurfaceState();
}

class _VideoSurfaceState extends ConsumerState<VideoSurface> {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _cc = true;
  double _speed = 1.0;
  bool _started = false;
  bool _completedSent = false;
  final _quartiles = <int>{};
  final _watch = Stopwatch();
  bool _keyOn = false;

  VideoHistoryController get _history => ref.read(videoHistoryProvider.notifier);

  @override
  void initState() {
    super.initState();
    videoMuted.addListener(_volume);
    _attach();
  }

  void _attach() {
    final h = widget.handle;
    h.controller.then((c) {
      if (!mounted || h != widget.handle) return;
      setState(() {
        _c = c;
        _failed = c == null;
      });
      c?.addListener(_tick);
      _apply();
    });
  }

  @override
  void didUpdateWidget(VideoSurface old) {
    super.didUpdateWidget(old);
    if (old.handle != widget.handle) {
      _c?.removeListener(_tick);
      _leave();
      _c = null;
      _failed = false;
      _attach();
    } else if (old.active != widget.active) {
      _apply();
    }
  }

  void _volume() {
    final c = _c;
    if (c != null && !widget.handle.disposed) c.setVolume(videoMuted.value ? 0 : 1);
    if (mounted) setState(() {});
  }

  void _apply() {
    _setKeys(widget.active);
    final c = _c;
    if (c == null || widget.handle.disposed) return;
    c.setVolume(videoMuted.value ? 0 : 1);
    if (widget.active) {
      if (!_started) {
        _started = true;
        _completedSent = false;
        _quartiles.clear();
        _watch
          ..reset()
          ..start();
        _history.started(widget.video, widget.source);
      }
      c.play();
    } else {
      c.pause();
      _leave();
    }
  }

  /// Leaving the video: a skip when it was under 2 seconds.
  void _leave() {
    if (!_started) return;
    _started = false;
    _watch.stop();
    if (!_completedSent && _watch.elapsedMilliseconds < quickSkipMs) {
      _history.skipped(widget.video, _watch.elapsedMilliseconds, widget.source);
    }
  }

  void _tick() {
    final c = _c;
    if (c == null || !widget.active || !_started) return;
    final v = c.value;
    final pos = v.position.inMilliseconds, dur = v.duration.inMilliseconds;
    for (final q in quartilesReached(pos, dur)) {
      if (_quartiles.add(q)) _history.quartile(widget.video, q, pos, widget.source);
    }
    if (v.isCompleted && !_completedSent) {
      _completedSent = true;
      _history.completed(widget.video, dur, widget.source);
      if (mounted) setState(() {});
    }
  }

  void _setKeys(bool on) {
    if (on == _keyOn) return;
    _keyOn = on;
    if (on) {
      HardwareKeyboard.instance.addHandler(_key);
    } else {
      HardwareKeyboard.instance.removeHandler(_key);
    }
  }

  /// Volume-up unmutes (the system still changes the volume: not handled).
  bool _key(KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.audioVolumeUp && videoMuted.value) _unmute();
    return false;
  }

  void _unmute() {
    videoMuted.value = false;
    _history.unmuted(widget.video, widget.source);
  }

  void _toggleSound() {
    if (videoMuted.value) {
      _unmute();
    } else {
      videoMuted.value = true;
    }
  }

  void _replay() {
    final c = _c;
    if (c == null) return;
    _completedSent = false;
    _quartiles.clear();
    _started = false;
    c.seekTo(Duration.zero).then((_) {
      if (mounted) _apply();
    });
    setState(() {});
  }

  @override
  void dispose() {
    videoMuted.removeListener(_volume);
    _setKeys(false);
    _c?.removeListener(_tick);
    if (_c != null && !widget.handle.disposed) _c!.pause();
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = VideoStrings.of(context);
    final c = _c;
    final lang = s.lang;
    const onVideo = FPalette.white;
    Widget picture;
    if (_failed) {
      picture = Center(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Text(s.cannotPlay, textAlign: TextAlign.center, style: FType.body.copyWith(color: onVideo)),
        ),
      );
    } else if (c == null) {
      picture = const Center(child: CircularProgressIndicator(color: onVideo));
    } else {
      picture = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
        child: Center(
          child: AspectRatio(
            aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 9 / 16,
            child: VideoPlayer(c),
          ),
        ),
      );
    }
    return ColoredBox(
      color: FhemtColors.dark.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          picture,
          if (c != null)
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (context, v, _) => Stack(
                fit: StackFit.expand,
                children: [
                  if (_cc && v.caption.text.isNotEmpty)
                    Positioned(
                      left: KSpace.lg,
                      right: KSpace.lg,
                      bottom: widget.bottomInset + 120,
                      child: ClosedCaption(
                        text: v.caption.text,
                        textStyle: FType.bodyStrong.copyWith(color: onVideo, fontSize: 16),
                      ),
                    ),
                  if (v.isCompleted)
                    Center(
                      child: FilledButton.icon(
                        key: const ValueKey('video-replay'),
                        style: FhemtColors.mainButton(context.fc.brand),
                        onPressed: _replay,
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(s.replay),
                      ),
                    )
                  else if (!v.isPlaying && v.isInitialized && widget.active && v.position > Duration.zero)
                    const IgnorePointer(child: Center(child: Icon(Icons.play_arrow_rounded, size: 72, color: onVideo))),
                  if (v.isBuffering && v.isPlaying)
                    const Center(child: CircularProgressIndicator(color: onVideo)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: widget.bottomInset,
                    child: VideoProgressIndicator(c, allowScrubbing: true),
                  ),
                ],
              ),
            ),
          // controls: top end
          PositionedDirectional(
            top: widget.topInset + KSpace.sm,
            end: KSpace.xs,
            child: Column(
              children: [
                _RoundButton(
                  key: const ValueKey('video-sound'),
                  icon: videoMuted.value ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  tooltip: videoMuted.value ? s.soundOn : s.soundOff,
                  onTap: _toggleSound,
                ),
                _RoundButton(
                  key: const ValueKey('video-cc'),
                  icon: _cc ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded,
                  tooltip: s.captions,
                  onTap: () => setState(() => _cc = !_cc),
                ),
                _RoundButton(
                  key: const ValueKey('video-speed'),
                  label: _speed == 1.0 ? '1x' : '1.25x',
                  tooltip: s.speed,
                  onTap: () {
                    setState(() => _speed = _speed == 1.0 ? 1.25 : 1.0);
                    if (c != null && !widget.handle.disposed) c.setPlaybackSpeed(_speed);
                  },
                ),
              ],
            ),
          ),
          // title + "Practice this": bottom
          PositionedDirectional(
            start: KSpace.lg,
            end: 64,
            bottom: widget.bottomInset + KSpace.lg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.video.titleIn(lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FType.bodyStrong.copyWith(color: onVideo),
                ),
                if (widget.onPractice != null) ...[
                  const SizedBox(height: KSpace.sm),
                  FilledButton.icon(
                    key: const ValueKey('video-practice'),
                    style: FhemtColors.mainButton(context.fc.brand),
                    onPressed: () {
                      _c?.pause();
                      widget.onPractice!();
                    },
                    icon: const Icon(Icons.edit_note_rounded),
                    label: Text(s.practiceThis),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, this.icon, this.label, required this.tooltip, required this.onTap});

  final IconData? icon;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KSpace.sm),
    child: Tooltip(
      message: tooltip,
      child: Material(
        color: FPalette.scrim80,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: icon != null
                  ? Icon(icon, color: FPalette.white)
                  : Text(label ?? '', style: FType.label.copyWith(color: FPalette.white)),
            ),
          ),
        ),
      ),
    ),
  );
}
