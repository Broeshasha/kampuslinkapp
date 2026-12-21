import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../../data/home/art_manifest.dart';
import '../../look.dart';
import '../../tokens.dart';
import 'chapter_art.dart';

/// The pictures of a subject (founder 16 Dec: "pictures to make the app
/// more beautiful"): a module's chapter pictures, one after the other with a
/// slow cross-fade every few seconds (chemistry: ch1, ch2, ch3 ...).
///
/// - Starts at [chapterId] when given, else at the chapter the student is
///   on (ArtScope.current), else at chapter 1.
/// - [modules]: one picture per module instead ("Today's cards": all the
///   student's subjects).
/// - Never blank: ArtFallbackTile first, the picture fades in over it.
/// - Still (no timer) when animations are off (Android "remove animations",
///   the in-app switch), when the tab is not shown (TickerMode), with fewer
///   than 2 pictures, or when [SubjectArt.rotation] is off (screenshots).
/// - Low memory: only the shown picture and the next one are kept; bitmaps
///   are decoded at the tile's size; [small] tiles take the lite files.
class SubjectArt extends StatefulWidget {
  const SubjectArt({
    super.key,
    this.subject,
    this.moduleId,
    this.modules,
    this.chapterId,
    this.shape = ArtShape.square,
    this.icon,
    this.radius = 16,
    this.small = false,
    this.rotate = true,
    this.fallback,
  });

  /// Fallback colour + icon; also picks the module when [moduleId] is null.
  final FSubject? subject;
  final int? moduleId;
  final List<int>? modules;
  final String? chapterId;
  final ArtShape shape;
  final IconData? icon;
  final double radius;

  /// A small tile (icon size): the lite file (half size) when there is one.
  final bool small;
  final bool rotate;

  /// Drawn when there is no picture (and under it while it loads); null =
  /// ArtFallbackTile. A screen whose old icon tile must stay as it was when
  /// there is no art (normal release builds) passes it here.
  final Widget? fallback;

  /// Off in tests / screenshots that want one fixed picture.
  static bool rotation = true;

  /// Data saver (polish 8, set at the app root): the small picture size.
  static bool saveData = false;

  /// About every 4.5 s (each tile a little apart, so they never all change
  /// at once).
  static const period = Duration(milliseconds: 4500);
  static const fade = Duration(milliseconds: 900);

  /// The chapter ids this tile shows, in order (pure: unit tested).
  static List<String> keysFor(
    ArtScope? scope, {
    FSubject? subject,
    int? moduleId,
    List<int>? modules,
    String? chapterId,
  }) {
    if (scope == null) return const [];
    final m = scope.manifest;
    if (modules != null) {
      return [
        for (final id in modules)
          ?(m.rotationFor(id, start: scope.current[id]).firstOrNull),
      ];
    }
    final module =
        moduleId ?? ArtManifest.moduleOf(chapterId) ?? scope.moduleFor(subject);
    if (module == null) {
      return chapterId != null && m[chapterId]?.files.isNotEmpty == true
          ? [chapterId]
          : const [];
    }
    return m.rotationFor(module, start: chapterId ?? scope.current[module]);
  }

  @override
  State<SubjectArt> createState() => _SubjectArtState();
}

class _SubjectArtState extends State<SubjectArt> {
  ArtScope? _scope;
  List<String> _keys = const [];
  int _i = 0;
  bool _small = false;
  bool _ticker = true;
  bool _reduce = false;
  Timer? _timer;

  /// url -> bytes: only the shown picture and the next one.
  final Map<String, Uint8List> _got = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ArtScope.of(context);
    _ticker = TickerMode.valuesOf(context).enabled;
    final look = FhemtLook.of(context);
    _reduce = look.reduceMotion || look.lite; // lite: no rotation (fewer decodes)
    _small = widget.small || look.lite || SubjectArt.saveData;
    _resolve();
    _schedule();
  }

  @override
  void didUpdateWidget(SubjectArt old) {
    super.didUpdateWidget(old);
    _resolve();
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _resolve() {
    final keys = SubjectArt.keysFor(
      _scope,
      subject: widget.subject,
      moduleId: widget.moduleId,
      modules: widget.modules,
      chapterId: widget.chapterId,
    );
    if (listEquals(keys, _keys)) return;
    _keys = keys;
    _i = 0;
    _got.clear();
    _timer?.cancel();
    _timer = null;
    _load(0);
    _load(1);
  }

  String? _url(int i) => _keys.isEmpty
      ? null
      : _scope?.manifest[_keys[i % _keys.length]]?.url(
          widget.shape,
          small: _small,
        );

  void _load(int i) {
    final url = _url(i);
    final loader = _scope?.loader;
    if (url == null || loader == null || _got.containsKey(url)) return;
    final keys = _keys;
    loader(url).then((b) {
      if (!mounted || b == null || !identical(keys, _keys)) return;
      // still the shown or the next one?
      if (url != _url(_i) && url != _url(_i + 1)) return;
      setState(() => _got[url] = b);
    }, onError: (_) {});
  }

  void _schedule() {
    final want =
        widget.rotate &&
        SubjectArt.rotation &&
        _keys.length > 1 &&
        _ticker &&
        !_reduce;
    if (!want) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final apart = Duration(milliseconds: (_keys.first.hashCode % 7) * 150);
    _timer = Timer.periodic(SubjectArt.period + apart, (_) => _advance());
  }

  void _advance() {
    if (!mounted || _keys.length < 2) return;
    final next = _url(_i + 1);
    if (next == null || !_got.containsKey(next)) {
      _load(_i + 1); // not here yet: try again next time
      return;
    }
    setState(() {
      final old = _url(_i);
      _i = (_i + 1) % _keys.length;
      if (old != next && old != _url(_i + 1)) _got.remove(old);
    });
    _load(_i + 1); // preload only the next one
  }

  /// Full widths of the files (manifest `sizes`), lite = half.
  static const _fullWidth = {
    ArtShape.square: 320,
    ArtShape.wide: 960,
    ArtShape.tall: 432,
  };
  static const _aspect = {
    ArtShape.square: 1.0,
    ArtShape.wide: 2.0,
    ArtShape.tall: 432 / 768,
  };

  @override
  Widget build(BuildContext context) {
    final key = _keys.isEmpty ? null : _keys[_i % _keys.length];
    final fallback = widget.fallback ?? ArtFallbackTile(
      subject: widget.subject,
      tint: _scope?.manifest[key]?.tint,
      icon: widget.icon,
      radius: widget.radius,
      shape: widget.shape,
    );
    if (key == null) return fallback;
    final url = _url(_i);
    final bytes = url == null ? null : _got[url];
    final look = FhemtLook.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          fallback,
          LayoutBuilder(
            builder: (context, box) {
              int? cw;
              if (box.maxWidth.isFinite && box.maxHeight.isFinite) {
                // cover: wide enough for the box's height too
                final w = math.max(
                  box.maxWidth,
                  box.maxHeight * _aspect[widget.shape]!,
                );
                final full = _fullWidth[widget.shape]! ~/ (_small ? 2 : 1);
                cw = math.min((w * dpr).ceil(), full);
                if (cw <= 0) cw = null;
              }
              return AnimatedSwitcher(
                duration: look.d(SubjectArt.fade),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (cur, prev) => Stack(
                  fit: StackFit.expand,
                  children: [...prev, ?cur],
                ),
                child: bytes == null
                    ? const SizedBox.shrink(key: ValueKey('subject-art-none'))
                    : KeyedSubtree(
                        key: ValueKey('subject-art:$url'),
                        child: artPicture(bytes, url, cacheWidth: cw),
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}
