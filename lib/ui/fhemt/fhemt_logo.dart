import 'package:kampuslink/core/theme/palette.dart';
import 'package:flutter/material.dart';

import 'fhemt_logo_paths.dart';

/// The Fhemt mark (the app icon): navy rounded tile, thin amber frame, white
/// fa (ف) with an amber sparkle as its dot. Drawn from vector paths, so it is
/// sharp at any size and needs no asset load (ready on the first frame).
/// Paths come from tools/brand/build_brand.py (same drawing as the launcher
/// icon). `animate`: gentle pop-in (instant when the phone asks for reduced
/// motion).
class FhemtLogo extends StatelessWidget {
  const FhemtLogo({
    super.key,
    this.size = 96,
    this.animate = false,
    this.semanticLabel = 'Fhemt',
  });

  final double size;
  final bool animate;
  final String semanticLabel;

  static const navy = FPalette.logoNavy;
  static const amber = FPalette.spark;

  @override
  Widget build(BuildContext context) {
    final logo = Semantics(
      label: semanticLabel,
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: _FhemtLogoPainter()),
      ),
    );
    if (!animate || MediaQuery.disableAnimationsOf(context)) return logo;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.6, end: 1.0),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: t, child: child),
      ),
      child: logo,
    );
  }
}

class _FhemtLogoPainter extends CustomPainter {
  const _FhemtLogoPainter();

  static final _frame = parseFhemtPath(fhemtFramePath)
    ..fillType = PathFillType.evenOdd;
  static final _head = parseFhemtPath(fhemtHeadPath)
    ..fillType = PathFillType.evenOdd;
  static final _bowl = parseFhemtPath(fhemtBowlPath);
  static final _sparkle = parseFhemtPath(fhemtSparklePath);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / 1024;
    canvas.save();
    canvas.scale(k);
    final paint = Paint()..isAntiAlias = true;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 1024, 1024),
        const Radius.circular(fhemtTileRadius),
      ),
      paint..color = FhemtLogo.navy,
    );
    canvas.drawPath(_frame, paint..color = FhemtLogo.amber);
    paint.color = FPalette.white;
    canvas.drawPath(_head, paint);
    canvas.drawPath(_bowl, paint);
    canvas.drawPath(_sparkle, paint..color = FhemtLogo.amber);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FhemtLogoPainter oldDelegate) => false;
}

/// Parses the absolute M / L / C / Z path data written by build_brand.py.
@visibleForTesting
Path parseFhemtPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MLCZ]|-?\d+(?:\.\d+)?').allMatches(d).toList();
  var i = 0;
  double n() => double.parse(tokens[i++].group(0)!);
  var cmd = 'M';
  while (i < tokens.length) {
    final t = tokens[i].group(0)!;
    if ('MLCZ'.contains(t)) {
      cmd = t;
      i++;
      if (cmd == 'Z') {
        path.close();
        continue;
      }
    }
    switch (cmd) {
      case 'M':
        path.moveTo(n(), n());
        cmd = 'L'; // extra pairs after M are line-tos
      case 'L':
        path.lineTo(n(), n());
      case 'C':
        path.cubicTo(n(), n(), n(), n(), n(), n());
      default:
        i++;
    }
  }
  return path;
}
