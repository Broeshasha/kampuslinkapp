import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('bad format never reaches the server', (t) async {
    var calls = 0;
    await t.pumpWidget(_app(UsernameView(
      suggestions: const ['swift_comet42'],
      onSubmit: (_) async {
        calls++;
        return null;
      },
    )));
    await t.enterText(find.byType(TextField), 'ab');
    await t.tap(find.text('Start'));
    await t.pump();
    expect(calls, 0);
    expect(find.text('3 to 20 characters: a-z, 0-9, _ or .'), findsOneWidget);
  });

  testWidgets('server reasons are shown; a suggestion fills the field', (t) async {
    final sent = <String>[];
    await t.pumpWidget(_app(UsernameView(
      suggestions: const ['swift_comet42', 'calm_prism07'],
      onSubmit: (name) async {
        sent.add(name);
        return UsernameProblem.taken;
      },
    )));
    await t.tap(find.text('@calm_prism07'));
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(sent, ['calm_prism07']);
    expect(find.text('This name is taken'), findsOneWidget);
  });

  testWidgets('reroll shows 3 new names', (t) async {
    await t.pumpWidget(_app(UsernameView(
      suggestions: const ['swift_comet42'],
      onReroll: () async => ['bold_atom11', 'keen_orbit22', 'wild_helix33'],
    )));
    await t.tap(find.text('Another one'));
    await t.pumpAndSettle();
    expect(find.text('@keen_orbit22'), findsOneWidget);
    expect(find.text('@swift_comet42'), findsNothing);
  });
}
