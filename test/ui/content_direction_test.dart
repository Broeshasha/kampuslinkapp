import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';

void main() {
  test('Arabic content stays right-to-left whatever the app language', () {
    expect(contentDirection('من يتعرف على الرامزة؟'), TextDirection.rtl);
    expect(contentDirection('الرامزة المضادة لـ ARNt'), TextDirection.rtl);
    expect(contentDirection('Qui reconnaît le codon ?'), TextDirection.ltr);
  });
}
