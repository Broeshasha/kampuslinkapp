// Colour pass (founder 9 Dec, docs/claude/COLOURS.md): calm tinted surfaces,
// dark grey (never pure black), no pure white text, AA contrast, soft coral
// for a wrong answer (+ a shake), long eased fades, lite = flat.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_tint.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/motion.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

/// Colourfulness 0..1 (max - min channel): neutrals stay near 0.
double _chroma(Color c) {
  final v = [c.r, c.g, c.b]..sort();
  return v.last - v.first;
}

void main() {
  test('dark mode = dark grey, never pure black; text never pure white', () {
    final d = FhemtColors.dark;
    for (final c in [d.bg, d.surface, d.surfaceRaised, d.surfaceSunken]) {
      expect(c, isNot(const Color(0xFF000000)));
      expect(c.computeLuminance(), lessThan(0.02)); // still dark
    }
    // page about #121212-#1A1A1A
    expect(d.bg.computeLuminance(), inInclusiveRange(0.005, 0.012));
    expect(d.text, isNot(const Color(0xFFFFFFFF)));
    expect(KampusColors.dark.textPrimary, isNot(const Color(0xFFFFFFFF)));
  });

  test('surfaces are soft neutrals (a hint of tint, not saturated)', () {
    for (final c in [FhemtColors.light, FhemtColors.dark]) {
      for (final s in [c.bg, c.surface, c.surfaceRaised, c.surfaceSunken, c.hairline]) {
        expect(_chroma(s), lessThan(0.06), reason: '$s');
      }
    }
  });

  test('old screens and new screens share the same values (one system)', () {
    for (final (f, k) in [
      (FhemtColors.light, KampusColors.light),
      (FhemtColors.dark, KampusColors.dark),
    ]) {
      expect(k.background, f.bg);
      expect(k.surface, f.surface);
      expect(k.textPrimary, f.text);
      expect(k.textSecondary, f.textSoft);
      expect(k.success, f.success);
      expect(k.danger, f.danger);
    }
  });

  test('AA: text tokens >= 4.5, colour tokens used as text >= 4.5, both themes', () {
    for (final c in [FhemtColors.light, FhemtColors.dark]) {
      for (final bg in [c.bg, c.surface, c.surfaceRaised, c.surfaceSunken]) {
        for (final fg in [
          c.text, c.textSoft, c.textFaint, c.brandText, c.success, c.wrong,
          c.danger, c.warning, c.xp, c.night, c.ice, c.bot,
        ]) {
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5), reason: '$fg on $bg (${c.brightness})');
        }
      }
      // feedback colours on their own soft fills (answer tiles)
      for (final a in [c.success, c.wrong]) {
        expect(contrastRatio(c.text, c.tint(a, 0.18)), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(a, c.tint(a, 0.18)), greaterThanOrEqualTo(3)); // icons
      }
      // the amber spark with its label
      expect(contrastRatio(c.onSpark, c.spark), greaterThanOrEqualTo(4.5));
    }
  });

  test('wrong answer is a soft coral, not the alarm red', () {
    for (final c in [FhemtColors.light, FhemtColors.dark]) {
      expect(c.wrong, isNot(c.danger));
      final h = HSLColor.fromColor(c.wrong).hue;
      expect(h, inInclusiveRange(8, 25), reason: 'coral hue'); // red-orange, not pure red
    }
  });

  test('wash: calm (5-14 %), long eased fade with many stops, ends at the page', () {
    for (final c in [FhemtColors.light, FhemtColors.dark]) {
      expect(washAlpha(c), inInclusiveRange(0.05, 0.14));
      final g = easedFade(washTop(c, c.subject(FSubject.physics)), c.bg);
      expect(g.colors.length, greaterThanOrEqualTo(12));
      expect(g.colors.first, washTop(c, c.subject(FSubject.physics)));
      expect(g.colors.last, c.bg);
      // eased: the last steps change very little (no visible end of the tint)
      final n = g.colors.length;
      double d(Color a, Color b) => (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
      expect(d(g.colors[n - 2], g.colors[n - 1]), lessThan(d(g.colors[n ~/ 2], g.colors[n ~/ 2 + 1])));
    }
  });

  Widget app(Widget child, {bool lite = false}) => MaterialApp(
    home: FhemtDeviceLite(lite: lite, child: Scaffold(body: child)),
  );

  testWidgets('lite: Home tint and subject wash are flat (no gradient)', (t) async {
    for (final lite in [true, false]) {
      await t.pumpWidget(app(
        Column(children: [
          HomeTint(accent: FhemtColors.light.brand, child: const SizedBox(height: 50)),
          AccentWash(accent: FhemtColors.light.brand, child: const SizedBox(height: 50)),
        ]),
        lite: lite,
      ));
      final gradients = t
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((b) => b.decoration is BoxDecoration && (b.decoration as BoxDecoration).gradient != null);
      expect(gradients.isEmpty, lite, reason: 'lite $lite');
    }
  });

  testWidgets('a wrong answer shakes once, then rests; still with reduce motion', (t) async {
    Widget shake(bool on, {bool reduce = false}) => MaterialApp(
      home: FhemtLook(
        forceReduceMotion: reduce,
        child: WrongShake(active: on, child: const SizedBox(width: 10, height: 10)),
      ),
    );
    double x() => t
        .widget<Transform>(find.descendant(of: find.byType(WrongShake), matching: find.byType(Transform)).first)
        .transform
        .getTranslation()
        .x;
    Offset dx() => x() == 0 ? Offset.zero : const Offset(1, 0);
    await t.pumpWidget(shake(false));
    await t.pumpWidget(shake(true));
    await t.pump(const Duration(milliseconds: 40));
    expect(dx(), isNot(Offset.zero));
    await t.pump(WrongShake.time);
    expect(dx(), Offset.zero);
    await t.pumpWidget(shake(false, reduce: true));
    await t.pumpWidget(shake(true, reduce: true));
    await t.pump(const Duration(milliseconds: 40));
    expect(dx(), Offset.zero);
  });
}
