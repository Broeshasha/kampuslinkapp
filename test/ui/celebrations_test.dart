// Polish 11: celebrations.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/celebration_burst.dart';
import 'package:kampuslink/ui/fhemt/celebrate.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart' show GameFeedback;
import 'package:kampuslink/ui/fhemt/look.dart';

Widget _app(Widget child, {bool lite = false}) => MaterialApp(
      home: FhemtDeviceLite(lite: lite, child: Scaffold(body: SizedBox(width: 300, height: 400, child: child))),
    );

void main() {
  testWidgets('win moment: confetti also on lite phones (light version)', (t) async {
    for (final lite in [false, true]) {
      await t.pumpWidget(_app(const Stack(children: [WinMoment(feedback: false)]), lite: lite));
      await t.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(of: find.byType(CelebrationBurst), matching: find.byType(CustomPaint)),
        findsOneWidget,
        reason: 'lite $lite',
      );
      await t.pump(const Duration(seconds: 2));
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('count-up ends on the number (Western digits)', (t) async {
    await t.pumpWidget(_app(const CountUp(value: 50, prefix: '+', suffix: ' XP')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('+50 XP'), findsNothing);
    await t.pumpAndSettle();
    expect(find.text('+50 XP'), findsOneWidget);
  });

  testWidgets('a right answer = a medium vibration', (t) async {
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') calls.add('${c.arguments}');
      return null;
    });
    GameFeedback.right();
    await t.pump();
    expect(calls, contains('HapticFeedbackType.mediumImpact'));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
}
