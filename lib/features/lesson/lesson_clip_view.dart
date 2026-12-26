import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/device/data_saver.dart';
import '../../core/logging/logger.dart';
import '../../core/theme/tokens.dart';
import '../../data/clips/clip_files.dart';
import '../../data/clips/clip_providers.dart';
import '../../data/clips/lesson_clips.dart';
import '../../data/content/content_source.dart' show cdnBaseUrl;
import '../../data/sync/download_stats.dart' show formatBytes;
import '../../l10n/app_localizations.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/tokens.dart';

/// A player for a file on the phone (or, on the web, an address).
/// Tests replace it.
typedef ClipControllerFactory = VideoPlayerController Function(String pathOrUrl);

final clipControllerFactoryProvider = Provider<ClipControllerFactory>(
  (ref) => (pathOrUrl) => pathOrUrl.startsWith('https://')
      ? VideoPlayerController.networkUrl(
          Uri.parse(pathOrUrl),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        )
      : clipFileController(pathOrUrl),
);

/// Who holds the one player.
abstract interface class ClipOwner {
  /// It is on screen and playing (or starting).
  bool get clipActive;

  /// Another clip took the player.
  void clipTaken();
}

/// ONE video controller for all lesson clips (2 GB phones): a new clip gets
/// a player only after the last one is disposed.
class ClipStage extends ChangeNotifier {
  /// The list must stand still this long before a clip starts by itself, or
  /// an old player is closed: scrolling stays smooth on cheap phones.
  static const stillFor = Duration(milliseconds: 250);

  Timer? _quiet;

  /// The student is scrolling (or just was).
  bool get moving => _quiet != null;

  void moved() {
    _quiet?.cancel();
    _quiet = Timer(stillFor, () {
      _quiet = null;
      notifyListeners();
    });
  }

  ClipOwner? _owner;
  VideoPlayerController? _c;
  Future<void> _closing = Future<void>.value();

  /// [force]: the student tapped this clip. Otherwise a playing clip keeps
  /// the player.
  bool claim(ClipOwner o, {bool force = false}) {
    final old = _owner;
    if (identical(old, o)) return true;
    if (old != null && old.clipActive && !force) return false;
    _drop();
    _owner = o;
    old?.clipTaken();
    return true;
  }

  /// null = cannot play, or another clip took over meanwhile.
  Future<VideoPlayerController?> open(ClipOwner o, VideoPlayerController Function() make, {required bool Function() may}) async {
    await _closing;
    if (!identical(_owner, o) || _c != null || !may()) return null;
    VideoPlayerController? c;
    try {
      c = _c = make();
      await c.initialize().timeout(const Duration(seconds: 15));
      if (!identical(_c, c)) return null; // dropped while starting
      await c.setVolume(0);
      return identical(_c, c) ? c : null;
    } catch (e) {
      appLog.info('lesson clip: ${e.runtimeType}');
      if (c != null && identical(_c, c)) _drop();
      return null;
    }
  }

  void release(ClipOwner o) {
    if (!identical(_owner, o)) return;
    _drop();
    _owner = null;
    // later: a clip can go while the page is being built or closed
    scheduleMicrotask(() {
      if (!_gone) notifyListeners();
    });
  }

  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    _quiet?.cancel();
    _drop();
    super.dispose();
  }

  /// The owner stopped playing: another visible clip may start.
  void idle() => notifyListeners();

  void _drop() {
    final c = _c;
    _c = null;
    if (c == null) return;
    final before = _closing;
    _closing = () async {
      await before;
      try {
        await c.dispose().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }();
  }
}

final clipStageProvider = Provider<ClipStage>((ref) {
  final s = ClipStage();
  ref.onDispose(s.dispose);
  return s;
});

/// One silent micro-clip in a lesson. The poster first, always at the same
/// size (nothing jumps); on Wi-Fi, or when it is already on the phone, it
/// plays by itself in a loop while at least 60 % of it is on screen. Mobile
/// data and "reduce motion": the poster, and the clip on a tap. Whatever
/// fails, the poster stays.
class LessonClipView extends ConsumerStatefulWidget {
  const LessonClipView({super.key, required this.clip, this.onShown, this.onPlayed, this.onReplayed});

  final LessonClip clip;

  /// Each at most once per opening of the lesson, except replays.
  final VoidCallback? onShown, onPlayed, onReplayed;

  static const visibleEnough = 0.6;
  static const aspect = 16 / 9;

  @override
  ConsumerState<LessonClipView> createState() => _LessonClipViewState();
}

class _LessonClipViewState extends ConsumerState<LessonClipView> implements ClipOwner {
  late final ClipStage _stage = ref.read(clipStageProvider);
  late final AppLifecycleListener _life;
  Timer? _poll;
  ScrollPosition? _position;
  final _routes = <ModalRoute<Object?>>[];

  /// Decoded at the size on screen; only while the clip is near the screen.
  ImageProvider? _poster;
  int _posterWidth = 640;
  bool _posterAsked = false, _near = false;
  VideoPlayerController? _c;

  double _fraction = 0;
  bool _foreground = true;
  bool _ticking = true;
  bool _still = false;

  /// The student's own choice: a tap starts it on any network, a second tap
  /// pauses it until the next one.
  bool _tapped = false, _paused = false;

  /// The tap of this moment: starts at once, scrolling or not.
  bool _now = false;

  /// Paused only because the list moves (its last picture stays): goes on
  /// from the same place when the list stands still.
  bool _held = false;

  /// The video is on the page (not before its first play: the poster).
  bool _drawn = false;
  bool _starting = false, _failed = false, _playing = false;
  bool _shownSent = false, _playedSent = false;

  /// May start by itself (file on the phone, or Wi-Fi); null = not asked.
  bool? _auto;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => _setForeground(false),
      onPause: () => _setForeground(false),
      onShow: () => _setForeground(true),
      onResume: () => _setForeground(true),
    );
    _stage.addListener(_evaluate);
    _startPoll();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  /// Pictures above can load, a sheet can open over the lesson: a scroll
  /// listener alone does not see it.
  void _startPoll() => _poll ??= Timer.periodic(const Duration(milliseconds: 400), (_) => _measure());

  void _setForeground(bool on) {
    _foreground = on;
    if (on) {
      _startPoll();
    } else {
      _poll?.cancel();
      _poll = null;
    }
    _evaluate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = FhemtLook.of(context).reduceMotion;
    _ticking = TickerMode.valuesOf(context).enabled;
    final p = Scrollable.maybeOf(context)?.position;
    if (!identical(p, _position)) {
      _position?.removeListener(_scrolled);
      _position = p?..addListener(_scrolled);
    }
    // the lesson's own route and the ones around it (tabs, dialogs)
    _routes.clear();
    BuildContext? at = context;
    while (at != null) {
      final r = ModalRoute.of(at);
      if (r != null) _routes.add(r);
      // not Navigator.of: from a navigator's own context it answers itself
      at = at.findAncestorStateOfType<NavigatorState>()?.context;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(LessonClipView old) {
    super.didUpdateWidget(old);
    if (old.clip.videoFile == widget.clip.videoFile) return;
    _letGo();
    _dropPoster();
    _tapped = _paused = _failed = false;
    _auto = null;
  }

  @override
  void dispose() {
    _poll?.cancel();
    _life.dispose();
    _position?.removeListener(_scrolled);
    _stage.removeListener(_evaluate);
    _dropPoster();
    _c = null;
    _playing = false;
    _stage.release(this);
    super.dispose();
  }

  // ------------------------------------------------------------ on screen?

  void _scrolled() {
    _stage.moved();
    final c = _c;
    if (_playing && !_held && c != null && c.value.isPlaying) {
      // decoding while the list moves makes it jerk on cheap phones
      _held = true;
      unawaited(c.pause().catchError((_) {}));
    }
    _measure();
  }

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    final Rect view;
    if (viewport is RenderBox && viewport.hasSize && viewport.attached) {
      view = viewport.localToGlobal(Offset.zero) & viewport.size;
    } else {
      view = Offset.zero & MediaQuery.sizeOf(context);
    }
    final me = box.localToGlobal(Offset.zero) & box.size;
    final seen = me.intersect(view);
    _fraction = me.height <= 0 || seen.height <= 0 || seen.width <= 0 ? 0 : seen.height / me.height;
    // the poster is ready a little before it comes into view, and its memory
    // goes back when the student is two screens away
    bool within(double screens) =>
        me.top < view.bottom + view.height * screens && me.bottom > view.top - view.height * screens;
    _near = within(2);
    _posterWidth = (me.width * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 1280);
    if (within(1)) {
      _askPoster();
    } else if (!_near && _posterAsked) {
      _poster == null ? _posterAsked = false : setState(_dropPoster);
    }
    _evaluate();
  }

  void _dropPoster() {
    final p = _poster;
    _poster = null;
    _posterAsked = false;
    if (p != null) unawaited(p.evict().then((_) {}, onError: (_) {})); // out of Flutter's image cache too
  }

  bool get _onScreen =>
      _fraction >= LessonClipView.visibleEnough && _foreground && _ticking && _routes.every((r) => r.isCurrent);

  @override
  bool get clipActive => _playing || _starting;

  @override
  void clipTaken() {
    _c = null;
    _playing = _held = false;
    _starting = _drawn = false;
    if (mounted) setState(() {});
  }

  void _evaluate() {
    if (!mounted) return;
    final on = _onScreen;
    if (on && !_shownSent) {
      _shownSent = true;
      widget.onShown?.call();
    }
    if (!on || _paused) {
      _now = false;
      _stop();
      // well out of view: the player's memory goes back, once the list
      // stands still
      if (!_foreground || (_fraction == 0 && !_stage.moving)) _letGo();
      return;
    }
    if (_held) {
      if (_stage.moving) return;
      _held = false;
      final c = _c;
      if (c != null) unawaited(c.play().catchError((_) {}));
      return;
    }
    if (_playing || _starting || _failed) return;
    // scrolling: nothing is downloaded, opened or started (the stage says
    // when the list stands still)
    if (!_may()) return;
    if (_tapped) {
      unawaited(_start());
      return;
    }
    if (_auto == true && !_still) {
      unawaited(_start());
    } else if (_auto == null && !_still) {
      unawaited(_askAuto());
    }
  }

  bool _may() => _now || !_stage.moving;

  Future<void> _askAuto() async {
    if (_asking) return;
    _asking = true;
    var auto = false;
    try {
      auto = await ref.read(clipFilesProvider).savedVideo(widget.clip) != null ||
          await ref.read(clipAutoDataProvider)();
    } catch (_) {}
    _asking = false;
    if (!mounted) return;
    _auto = auto;
    if (auto) _evaluate();
  }

  Future<void> _askPoster({bool force = false}) async {
    if (_poster != null || (_posterAsked && !force)) return;
    _posterAsked = true;
    final clip = widget.clip;
    final files = ref.read(clipFilesProvider);
    // only the student's own choice: the lite look of cheap phones turns the
    // saver on by default, and a ~50 KB poster must still show there
    final saver = ref.read(dataSaverChoiceProvider) ?? false;
    try {
      var bytes = await files.savedPoster(clip);
      // data saver on mobile data: nothing is fetched before a tap
      if (bytes == null && (force || !await SavingData.now(saver))) bytes = await files.poster(clip);
      if (!mounted || bytes == null || !identical(clip, widget.clip)) return;
      if (!_near && !force) {
        _posterAsked = false; // scrolled away meanwhile
        return;
      }
      final image = ResizeImage(MemoryImage(bytes), width: _posterWidth);
      setState(() => _poster = image);
    } catch (_) {}
  }

  // ------------------------------------------------------------ the player

  Future<void> _start() async {
    final c = _c;
    if (c != null) {
      _play(c);
      return;
    }
    if (!_stage.claim(this, force: _tapped)) return;
    setState(() => _starting = true);
    final clip = widget.clip;
    VideoPlayerController? made;
    try {
      final path = kIsWeb ? '$cdnBaseUrl${clip.videoUrl}' : await ref.read(clipFilesProvider).video(clip);
      if (!mounted || !identical(clip, widget.clip)) return;
      if (path != null) {
        final factory = ref.read(clipControllerFactoryProvider);
        if (!_may()) {
          // scrolled on during the download: the poster, and again when the
          // list stands still
          _stage.release(this);
          setState(() => _starting = false);
          return;
        }
        made = await _stage.open(this, () => factory(path), may: _may);
      }
    } catch (e) {
      appLog.info('lesson clip ${clip.id}: ${e.runtimeType}');
    }
    if (!mounted || !identical(clip, widget.clip) || !_starting) return;
    if (made == null && !_may()) {
      _stage.release(this);
      setState(() => _starting = false);
      return;
    }
    if (made == null) {
      // the poster stays; a tap tries again
      _stage.release(this);
      setState(() {
        _starting = false;
        _failed = true;
        _tapped = false;
      });
      return;
    }
    _c = made;
    unawaited(made.setLooping(!_still).catchError((_) {}));
    setState(() => _starting = false);
    _evaluate();
  }

  void _play(VideoPlayerController c) {
    _now = false;
    _drawn = true;
    unawaited(c.play().catchError((_) {}));
    if (!_playedSent) {
      _playedSent = true;
      widget.onPlayed?.call();
    }
    setState(() => _playing = true);
  }

  void _stop() {
    if (!_playing) return;
    final c = _c;
    if (c != null && !_held) unawaited(c.pause().catchError((_) {}));
    _held = false;
    setState(() => _playing = false);
    _stage.idle();
  }

  void _letGo() {
    if (_c == null && !_starting) return;
    _c = null;
    _starting = _drawn = false;
    _stage.release(this);
    if (mounted) setState(() {});
  }

  void _tap() {
    if (_starting) return;
    final ended = _still && _playing && (_c?.value.isCompleted ?? false);
    if (_playing && !ended) {
      _paused = true;
      _stop();
      return;
    }
    // play, or see it again from the start
    if (_playedSent) widget.onReplayed?.call();
    _tapped = _now = true;
    _paused = false;
    _failed = false;
    _playing = false;
    unawaited(_askPoster(force: true));
    final c = _c;
    if (c != null) unawaited(c.seekTo(Duration.zero).catchError((_) {}));
    setState(() {});
    _measure();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final l10n = AppLocalizations.of(context);
    final c = _c;
    final poster = _poster;
    final clip = widget.clip;
    final action = _playing ? l10n.clipPause : (_playedSent ? l10n.clipReplay : l10n.clipPlay);
    // a first tap that costs mobile data says how much
    final size = !_playedSent && !_starting && _auto == false && clip.bytes > 0 ? formatBytes(clip.bytes) : null;
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      onTap: _tap,
      label: [l10n.clipLabel, ...clip.labelsAr].join('، '),
      hint: action,
      child: GestureDetector(
        key: ValueKey('clip-${clip.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KRadius.card),
          child: AspectRatio(
            aspectRatio: LessonClipView.aspect,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: fc.surfaceSunken),
                if (poster != null)
                  Image(
                    image: poster,
                    key: const ValueKey('clip-poster'),
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                if (c != null && _drawn && c.value.isInitialized)
                  FittedBox(
                    child: SizedBox(
                      width: c.value.size.width > 0 ? c.value.size.width : 1280,
                      height: c.value.size.height > 0 ? c.value.size.height : 720,
                      child: VideoPlayer(c),
                    ),
                  ),
                PositionedDirectional(
                  end: KSpace.sm,
                  bottom: KSpace.sm,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: FPalette.shade.withValues(alpha: _playing ? 0.35 : 0.6),
                      borderRadius: BorderRadius.circular(FRadius.pill),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_starting)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: FPalette.white),
                            )
                          else
                            Icon(
                              _playing
                                  ? Icons.pause_rounded
                                  : (_playedSent ? Icons.replay_rounded : Icons.play_arrow_rounded),
                              size: 20,
                              color: FPalette.white,
                            ),
                          if (size != null) ...[
                            const SizedBox(width: 4),
                            Text(
                              size,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(color: FPalette.white, fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
