import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../data/home/art_manifest.dart';
import '../../fhemt_logo.dart' show FhemtLogo;
import '../../look.dart';
import '../../tokens.dart';

/// The art the Home tiles can draw: the manifest + how to load a picture.
/// No scope (tests, gallery) = every tile draws its fallback.
class ArtScope extends InheritedWidget {
  const ArtScope({
    super.key,
    required this.manifest,
    this.loader,
    this.modules = const {},
    this.current = const {},
    required super.child,
  });

  final ArtManifest manifest;
  final ArtLoader? loader;

  /// The student's module of each subject (their stream), for tiles that
  /// know only the subject. Missing = [defaultModule].
  final Map<FSubject, int> modules;

  /// The chapter the student is on in a module ("3003-ch2"), when the
  /// phone knows it cheaply (last level played, resume bar). Pictures of
  /// that module start there; else at chapter 1.
  final Map<int, String> current;

  static ArtScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArtScope>();

  /// The module whose pictures stand for [s].
  int? moduleFor(FSubject? s) => s == null ? null : modules[s] ?? defaultModule(s);

  /// The bac module of a subject (subjectForModule the other way round).
  static int? defaultModule(FSubject s) => switch (s) {
    FSubject.svt => 3001,
    FSubject.physics => 3002,
    FSubject.chemistry => 3003,
    FSubject.maths => 3004,
    FSubject.historyGeo => 3005,
    FSubject.philosophy => 3006,
    FSubject.english => 3007,
    FSubject.arabic => 3008,
    FSubject.french => 3009,
    _ => null,
  };

  @override
  bool updateShouldNotify(ArtScope old) =>
      old.manifest != manifest ||
      old.loader != loader ||
      !mapEquals(old.modules, modules) ||
      !mapEquals(old.current, current);
}

/// A loaded picture: WebP (V2) as a bitmap decoded at the tile's size
/// ([cacheWidth] in pixels, keeps memory low), SVG (V1) as a vector. A
/// broken file draws nothing (the fallback under it stays).
Widget artPicture(Uint8List b, String? url, {int? cacheWidth}) =>
    isBitmapArt(url)
    ? Image.memory(
        b,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      )
    : SvgPicture.memory(
        b,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );

/// A chapter picture in one of the 3 shapes (ART_MANIFEST.md). The fallback
/// tile is always drawn first (never blank); the SVG fades in over it once
/// it is on the phone (offline cache: ArtCache).
class ChapterArt extends StatefulWidget {
  const ChapterArt({
    super.key,
    required this.subject,
    this.chapterId,
    this.shape = ArtShape.square,
    this.icon,
    this.radius = 16,
  });

  /// null = no subject (general): the brand colour.
  final FSubject? subject;
  final String? chapterId;
  final ArtShape shape;

  /// The fallback's icon (null = the subject's icon).
  final IconData? icon;
  final double radius;

  @override
  State<ChapterArt> createState() => _ChapterArtState();
}

class _ChapterArtState extends State<ChapterArt> {
  String? _url;
  Future<Uint8List?>? _bytes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ChapterArt old) {
    super.didUpdateWidget(old);
    if (old.chapterId != widget.chapterId || old.shape != widget.shape) {
      _resolve();
    }
  }

  void _resolve() {
    final scope = ArtScope.of(context);
    final url = scope?.manifest[widget.chapterId]?.url(widget.shape);
    if (url == _url) return;
    _url = url;
    final loader = scope?.loader;
    _bytes = url == null || loader == null ? null : loader(url);
  }

  @override
  Widget build(BuildContext context) {
    final tint = ArtScope.of(context)?.manifest[widget.chapterId]?.tint;
    final fallback = ArtFallbackTile(
      subject: widget.subject,
      tint: tint,
      icon: widget.icon,
      radius: widget.radius,
      shape: widget.shape,
    );
    final bytes = _bytes;
    if (bytes == null) return fallback;
    final look = FhemtLook.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          fallback,
          FutureBuilder<Uint8List?>(
            future: bytes,
            builder: (context, snap) {
              final b = snap.data;
              if (b == null) return const SizedBox.shrink();
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: look.d(FMotion.slow),
                builder: (context, t, child) =>
                    Opacity(opacity: t, child: child),
                // Content V2 pictures (WebP: test builds), else SVG.
                // polish 12: decoded at the size on screen, not full size
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final cw = w.isFinite && w > 0
                        ? (w * MediaQuery.devicePixelRatioOf(context)).ceil()
                        : null;
                    return artPicture(b, _url, cacheWidth: cw);
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Never blank: the subject's colour (or the manifest tint), the subject's
/// icon, and a small amber spark (the brand's sparkle). Flat colours: fine
/// in lite mode.
class ArtFallbackTile extends StatelessWidget {
  const ArtFallbackTile({
    super.key,
    required this.subject,
    this.tint,
    this.icon,
    this.radius = 16,
    this.shape = ArtShape.square,
  });

  final FSubject? subject;
  final Color? tint;
  final IconData? icon;
  final double radius;
  final ArtShape shape;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final base = tint ?? (subject == null ? fc.brand : fc.subject(subject!));
    // calm tinted tile (colour pass 9 Dec): the subject colour mixed into
    // the surface, the subject colour itself only on the icon
    final look = FhemtLook.of(context);
    final light = fc.tint(base, 0.24);
    final soft = look.lite ? light : fc.tint(base, 0.10);
    final glyph = fc.readable(base);
    final ic = icon ?? subject?.icon ?? Icons.school_rounded;
    return LayoutBuilder(
      builder: (context, box) {
        final side = box.biggest.shortestSide.isFinite
            ? box.biggest.shortestSide
            : 96.0;
        final iconSize = (shape == ArtShape.wide ? side * 0.55 : side * 0.42)
            .clamp(18.0, 120.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: DecoratedBox(
            key: const ValueKey('art-fallback'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [light, soft],
              ),
            ),
            child: Stack(
              children: [
                // soft round shapes: depth without a picture
                PositionedDirectional(
                  end: -side * 0.18,
                  top: -side * 0.18,
                  child: _Disc(
                    size: side * 0.7,
                    color: base.withValues(alpha: 0.10),
                  ),
                ),
                PositionedDirectional(
                  start: -side * 0.12,
                  bottom: -side * 0.22,
                  child: _Disc(
                    size: side * 0.55,
                    color: base.withValues(alpha: 0.06),
                  ),
                ),
                Align(
                  alignment: shape == ArtShape.wide
                      ? AlignmentDirectional.centerEnd
                      : Alignment.center,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: shape == ArtShape.wide ? side * 0.12 : 0,
                    ),
                    child: Icon(ic, size: iconSize, color: glyph),
                  ),
                ),
                PositionedDirectional(
                  top: side * 0.1,
                  start: side * 0.1,
                  child: Icon(
                    Icons.auto_awesome,
                    size: (side * 0.16).clamp(10.0, 26.0),
                    color: FhemtLogo.amber,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
