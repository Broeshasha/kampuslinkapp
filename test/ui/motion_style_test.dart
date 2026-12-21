// Polish 10: one motion style.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/core/theme/tokens.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/motion.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

void main() {
  test('one token set: 280 in / 220 out, 8 %, 45 ms x 4, sheets 250, dialogs 150', () {
    expect(KMotion.pageIn.inMilliseconds, 280);
    expect(KMotion.pageOut.inMilliseconds, 220);
    expect(KMotion.slide, 0.08);
    expect(KMotion.stagger.inMilliseconds, 45);
    expect(KMotion.staggerCount, 4);
    expect(KMotion.sheet.inMilliseconds, 250);
    expect(KMotion.dialog.inMilliseconds, 150);
    expect(FMotion.curveIn, Curves.easeOutCubic);
    expect(FMotion.curveOut, Curves.easeInCubic);
    expect(FSpring.staggerMax, 4);
  });

  test('the app theme uses the one page transition', () {
    final t = AppTheme.lightWith(null);
    expect(t.pageTransitionsTheme.builders[TargetPlatform.android], isA<FhemtPageTransitionsBuilder>());
  });

  Future<void> push(WidgetTester t, {required bool lite}) async {
    await t.pumpWidget(FhemtDeviceLite(
      lite: lite,
      child: MaterialApp(
        key: ValueKey(lite),
        theme: ThemeData(pageTransitionsTheme: fhemtPageTransitions),
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const Text('next'))),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('pages: fade + slide; lite: fade only', (t) async {
    await push(t, lite: false);
    expect(find.ancestor(of: find.text('next'), matching: find.byType(SlideTransition)), findsWidgets);
    await t.pumpAndSettle();
    await push(t, lite: true);
    final slides = find.ancestor(of: find.text('next'), matching: find.byType(SlideTransition));
    expect(slides, findsNothing);
    expect(find.ancestor(of: find.text('next'), matching: find.byType(FadeTransition)), findsWidgets);
    await t.pumpAndSettle();
  });
}
