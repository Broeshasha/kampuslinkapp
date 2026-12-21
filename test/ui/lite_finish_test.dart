// Polish 6: lite mode finishing (no burst, no figure shimmer, smaller picture memory).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/render/compact_figure.dart';
import 'package:kampuslink/ui/celebration_burst.dart';
import 'package:kampuslink/ui/fhemt/look.dart';

Widget _app(Widget child, {required bool lite}) => MaterialApp(
      home: FhemtDeviceLite(lite: lite, child: Scaffold(body: SizedBox(width: 300, height: 300, child: child))),
    );

void main() {
  testWidgets('celebration burst: drawn normally, nothing in lite', (t) async {
    await t.pumpWidget(_app(const CelebrationBurst(style: 'confetti'), lite: false));
    expect(find.byType(CustomPaint), findsWidgets);
    final normal = find.descendant(of: find.byType(CelebrationBurst), matching: find.byType(AnimatedBuilder));
    expect(normal, findsOneWidget);
    await t.pumpWidget(_app(const CelebrationBurst(style: 'confetti'), lite: true));
    expect(find.descendant(of: find.byType(CelebrationBurst), matching: find.byType(AnimatedBuilder)), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('figure placeholder: still in lite (no endless animation)', (t) async {
    await t.pumpWidget(_app(const FigureShimmer(), lite: true));
    // a running repeat() would never settle
    await t.pumpAndSettle();
    await t.pumpWidget(_app(const FigureShimmer(), lite: false));
    await t.pump(const Duration(milliseconds: 300));
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('lite by hand: picture memory 40 MB', (t) async {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = 100 << 20;
    applyLowEndLimits();
    expect(cache.maximumSizeBytes, 40 << 20);
    expect(cache.maximumSize, 300);
    cache.maximumSizeBytes = 100 << 20;
    cache.maximumSize = 1000;
  });
}
