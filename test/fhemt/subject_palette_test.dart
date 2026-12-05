// Subject colours (founder 5 Dec): one colour per subject, AA contrast in
// light AND dark. Text >= 4.5:1, large text / icons >= 3:1.

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/tokens.dart' show moduleAccent;
import 'package:kampuslink/ui/fhemt/tokens.dart';

void main() {
  for (final c in [FhemtColors.light, FhemtColors.dark]) {
    final theme = c.isDark ? 'dark' : 'light';
    group('$theme theme', () {
      for (final s in FSubject.values) {
        test('${s.name}: text on the colour, colour as text, on its tint', () {
          final col = c.subject(s);
          // label / number drawn ON the subject colour (pill, buttons, nodes)
          expect(
            contrastRatio(c.onSubject(s), col),
            greaterThanOrEqualTo(4.5),
            reason: '${s.name} on-colour text',
          );
          // the colour used as text / icon on every page surface
          for (final bg in [c.bg, c.surface, c.surfaceRaised, c.surfaceSunken]) {
            expect(
              contrastRatio(col, bg),
              greaterThanOrEqualTo(4.5),
              reason: '${s.name} text on ${bg.toARGB32().toRadixString(16)}',
            );
          }
          // the colour as text on its own soft tint (chips, header cards)
          expect(
            contrastRatio(col, c.subjectTint(s)),
            greaterThanOrEqualTo(4.5),
            reason: '${s.name} on its tint',
          );
          // main text stays readable on the tint too
          expect(contrastRatio(c.text, c.subjectTint(s)), greaterThanOrEqualTo(4.5));
        });

        test('${s.name}: chapter accents stay readable', () {
          for (var i = 0; i < 6; i++) {
            final a = c.chapter(s, i);
            expect(contrastRatio(a, c.surface), greaterThanOrEqualTo(4.5));
            expect(contrastRatio(a, c.bg), greaterThanOrEqualTo(4.5));
            // large text / icons on the accent (map nodes) >= 3:1
            expect(
              contrastRatio(FhemtColors.onColor(a), a),
              greaterThanOrEqualTo(3),
            );
          }
        });
      }

      test('a bad CDN accent is made readable', () {
        for (final hex in ['#FFFF00', '#111111', '#00FF00', '#2BB673']) {
          final a = c.chapter(FSubject.svt, 0, cdnAccent: hex);
          expect(contrastRatio(a, c.surface), greaterThanOrEqualTo(4.5));
        }
      });
    });
  }

  test('subjects stay apart: no two tones nearly the same (per theme)', () {
    for (final dark in [false, true]) {
      final cols = [
        for (final s in FSubject.values)
          if (s != FSubject.general) dark ? s.dark : s.light,
      ];
      for (var i = 0; i < cols.length; i++) {
        for (var j = i + 1; j < cols.length; j++) {
          final a = cols[i], b = cols[j];
          final d =
              (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
          expect(d, greaterThan(0.12), reason: '$i vs $j ($dark)');
        }
      }
    }
  });

  test('module colour: bac -> subject, university -> old accent', () {
    expect(FhemtColors.light.module(3002), FSubject.physics.light);
    expect(FhemtColors.dark.module(3001), FSubject.svt.dark);
    expect(FhemtColors.light.module(997), moduleAccent(997));
  });
}
