import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/leave_guard.dart';

/// Polish 2: a back swipe in a live game asks "leave?"; normal pages never.
void main() {
  Future<void> open(WidgetTester tester, {required bool active, String lang = 'en'}) async {
    await tester.pumpWidget(MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => LeaveGuard(
                active: active,
                kind: LeaveKind.daily5,
                child: const Scaffold(body: Text('GAME')),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('GAME'), findsOneWidget);
  }

  testWidgets('live: Back asks; Keep playing stays; Leave closes', (tester) async {
    await open(tester, active: true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Leave today'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('leave-stay')));
    await tester.pumpAndSettle();
    expect(find.text('GAME'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('leave-go')));
    await tester.pumpAndSettle();
    expect(find.text('GAME'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('not live (results, normal page): Back closes at once', (tester) async {
    await open(tester, active: false);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('GAME'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('texts exist in ar / fr / en for the 3 live screens', (tester) async {
    for (final lang in ['ar', 'fr', 'en']) {
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (context) {
          for (final k in LeaveKind.values) {
            expect(leaveQuestion(context, k), isNotEmpty);
          }
          expect(leaveQuestion(context, LeaveKind.nightBattle),
              isNot(leaveQuestion(context, LeaveKind.quiz)));
          return const SizedBox();
        }),
      ));
    }
  });
}
