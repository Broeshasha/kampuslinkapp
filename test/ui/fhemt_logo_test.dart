import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/fhemt_logo.dart';
import 'package:kampuslink/ui/fhemt/fhemt_logo_paths.dart';

void main() {
  test('every logo path parses and stays on the 1024 canvas', () {
    const canvas = Rect.fromLTWH(0, 0, 1024, 1024);
    for (final d in [
      fhemtFramePath,
      fhemtHeadPath,
      fhemtBowlPath,
      fhemtSparklePath,
    ]) {
      final b = parseFhemtPath(d).getBounds();
      expect(b.isEmpty, isFalse);
      expect(canvas.inflate(0.5).contains(b.topLeft), isTrue);
      expect(canvas.inflate(0.5).contains(b.bottomRight), isTrue);
    }
    // the sparkle sits above the letter (it is the dot of the fa)
    final spark = parseFhemtPath(fhemtSparklePath).getBounds();
    final head = parseFhemtPath(fhemtHeadPath).getBounds();
    expect(spark.bottom, lessThan(head.top));
  });

  testWidgets('FhemtLogo draws at the asked size with a label', (t) async {
    await t.pumpWidget(
      const MaterialApp(home: Center(child: FhemtLogo(size: 48))),
    );
    expect(t.getSize(find.byType(FhemtLogo)), const Size(48, 48));
    expect(find.bySemanticsLabel('Fhemt'), findsOneWidget);
  });
}
