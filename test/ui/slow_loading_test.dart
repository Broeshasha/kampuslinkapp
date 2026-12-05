import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/shell_strings.dart';
import 'package:kampuslink/ui/states.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  const en = ShellStrings('en');

  testWidgets('a spinner turns into a message + Try again after 5 s', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(_app(LoadingView(onRetry: () => retries++)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(en.slowTitle), findsNothing);
    await tester.pump(const Duration(seconds: 4, milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(en.slowTitle), findsOneWidget);
    expect(find.text(en.tryAgain), findsOneWidget);
    await tester.tap(find.text(en.tryAgain));
    await tester.pump();
    expect(retries, 1);
    // waiting again: the spinner, then the message again after 5 s
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 5, milliseconds: 100));
    expect(find.text(en.slowTitle), findsOneWidget);
  });

  testWidgets('the message is in Arabic and French too', (tester) async {
    for (final (code, title) in [
      ('ar', const ShellStrings('ar').slowTitle),
      ('fr', const ShellStrings('fr').slowTitle),
    ]) {
      await tester.pumpWidget(_app(const LoadingView(), locale: Locale(code)));
      await tester.pump(const Duration(seconds: 6));
      expect(find.text(title), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a skeleton (SlowGuard) obeys the same rule', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      _app(SlowGuard(onRetry: () => retries++, child: const Text('skeleton'))),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('skeleton'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('skeleton'), findsNothing);
    await tester.tap(find.text(en.tryAgain));
    await tester.pump();
    expect(retries, 1);
    expect(find.text('skeleton'), findsOneWidget);
  });

  testWidgets('SlowSwitch: slow only while still waiting', (tester) async {
    Widget build(bool waiting) => _app(
      SlowSwitch(
        waiting: waiting,
        onRetry: () {},
        builder: (_, slow, _) => Text(slow ? 'slow' : 'normal'),
      ),
    );
    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('slow'), findsOneWidget);
    await tester.pumpWidget(build(false));
    expect(find.text('normal'), findsOneWidget);
  });
}
