import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/gallery/me_mock.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/me/me_view.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

Future<void> _pump(
  WidgetTester t,
  String variant, {
  String lang = 'en',
  bool offline = false,
}) async {
  t.view.physicalSize = const Size(412 * 3, 3000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: FhemtTheme.dark(),
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: FhemtLook(
        forceReduceMotion: true,
        child: Scaffold(
          body: MeView(data: mockMe(lang, variant), offline: offline),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('new guest: short version + calm save card', (t) async {
    await _pump(t, 'guest-new');
    expect(find.text('Save your progress'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('My road to the bac'), findsNothing);
    expect(find.text('League'), findsNothing);
    expect(find.text('Friends'), findsNothing);
    expect(find.text('Badges'), findsNothing);
  });

  testWidgets('guest day 3: the save card mentions the streak', (t) async {
    await _pump(t, 'guest-day3');
    expect(find.text('Keep your 3-day streak on any phone.'), findsOneWidget);
    expect(find.text('Badges'), findsOneWidget);
  });

  testWidgets('saved day 10: full profile, no save card', (t) async {
    await _pump(t, 'saved-day10');
    expect(find.text('Save your progress'), findsNothing);
    expect(find.text('My road to the bac'), findsOneWidget);
    expect(find.text('League'), findsOneWidget);
    expect(find.text('Friends'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });

  for (final lang in ['ar', 'fr', 'en']) {
    testWidgets('no wilaya anywhere on the profile ($lang)', (t) async {
      await _pump(t, 'saved-day10', lang: lang);
      for (final w in ['ولاية', 'الولاية', 'wilaya', 'Wilaya']) {
        expect(find.textContaining(w), findsNothing, reason: w);
      }
    });
  }

  testWidgets('offline: linking Google is off', (t) async {
    await _pump(t, 'guest-day3', offline: true);
    final b = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Link Google'),
    );
    expect(b.onPressed, isNull);
  });
}
