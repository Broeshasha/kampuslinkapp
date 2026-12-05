import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/render/math_text.dart';

/// Screenshot review 6 Dec: a game option "H3N+-CH(CH2-SH)-COO-" in an
/// Arabic game showed its final '-' at the front. Plain text (no maths)
/// takes MathText's quick path, which skipped the bidi_math exceptions.
void main() {
  Future<String> drawn(WidgetTester t, TextDirection dir) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Directionality(
          textDirection: dir,
          child: const Material(
            child: MathText('H3N+-CH(CH2-SH)-COO-', shrinkMath: true),
          ),
        ),
      ),
    );
    return t.widget<RichText>(find.byType(RichText).first).text.toPlainText();
  }

  testWidgets('RTL: a plain chemical formula is isolated left-to-right', (t) async {
    expect(await drawn(t, TextDirection.rtl), '\u2066H3N+-CH(CH2-SH)-COO-\u2069');
  });

  testWidgets('LTR: plain text unchanged', (t) async {
    expect(await drawn(t, TextDirection.ltr), 'H3N+-CH(CH2-SH)-COO-');
  });
}
