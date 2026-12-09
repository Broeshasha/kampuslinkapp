// One main-button style app-wide (UI review 6 Dec): white text on a fill
// darkened until it reads >= 4.5:1 (WCAG AA).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

void main() {
  group('mainFill: white text >= 4.5:1', () {
    for (final fc in [FhemtColors.light, FhemtColors.dark]) {
      final name = fc.isDark ? 'dark' : 'light';
      final accents = <String, Color>{
        'brand': fc.brand,
        'flame': fc.flame,
        'success': fc.success,
        'live': fc.live,
        'night': fc.night,
        'xp': fc.xp,
        for (final s in FSubject.values) s.name: fc.subject(s),
        for (final s in FSubject.values) '${s.name} ch3': fc.chapter(s, 3),
      };
      for (final e in accents.entries) {
        test('$name ${e.key}', () {
          final fill = FhemtColors.mainFill(e.value);
          expect(
            contrastRatio(FhemtColors.onMain, fill),
            greaterThanOrEqualTo(4.5),
          );
        });
      }
    }

    test('a colour already dark enough is kept', () {
      const c = Color(0xFF1B744A); // SVT light, white on it 5.76
      expect(FhemtColors.mainFill(c), c);
    });

    test('the Daily 5 orange: white text on it reads (was black text)', () {
      // colour pass 9 Dec: the light flame is already dark enough (kept)
      final fill = FhemtColors.mainFill(FhemtColors.light.flame);
      expect(contrastRatio(Colors.white, fill), greaterThanOrEqualTo(4.5));
    });
  });

  for (final theme in [FhemtTheme.light(), FhemtTheme.dark()]) {
    testWidgets(
      'Daily 5 «Start» = white text on an AA fill (${theme.brightness.name})',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(body: Daily5Card(state: Daily5State.ready)),
          ),
        );
        final style = t.widget<FilledButton>(find.byType(FilledButton)).style!;
        final fg = style.foregroundColor!.resolve({})!;
        final bg = style.backgroundColor!.resolve({})!;
        expect(fg, Colors.white);
        expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
        // progress only: no streak number on the card (it is in the header)
        expect(find.byKey(const ValueKey('daily5-count')), findsOneWidget);
      },
    );
  }

  testWidgets('theme FilledButton = white on an AA brand fill (dark too)', (
    t,
  ) async {
    for (final theme in [FhemtTheme.light(), FhemtTheme.dark()]) {
      final style = theme.filledButtonTheme.style!;
      final fg = style.foregroundColor!.resolve({})!;
      final bg = style.backgroundColor!.resolve({})!;
      expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
    }
  });
}
