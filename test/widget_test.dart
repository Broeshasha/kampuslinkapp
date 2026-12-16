import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/features/profile/language_picker.dart';

import 'helpers/pump_app.dart';

void main() {
  testWidgets('starts on Home in English on an English phone', (tester) async {
    await pumpApp(tester);
    expect(find.text('Fhemt'), findsOneWidget);
    expect(find.text('Study smarter. Even offline.'), findsOneWidget);
  });

  testWidgets('switching to Arabic is instant and right-to-left', (
    tester,
  ) async {
    await pumpApp(tester);
    // Nav V2: the profile is the avatar at the top (no Me tab)
    await tester.tap(find.byKey(const ValueKey('profile-avatar')));
    await tester.pumpAndSettle();
    // new Me (5 Dec): the language picker is in Settings, behind the gear
    await tester.tap(find.byKey(const ValueKey('me-settings-icon')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('\u0627\u0644\u0639\u0631\u0628\u064a\u0629'));
    await tester.pumpAndSettle();
    final dir = Directionality.of(tester.element(find.byType(LanguagePicker)));
    expect(dir, TextDirection.rtl);
  });

  test('unsupported phone language falls back to French', () {
    expect(resolveLocale(const [Locale('de')], const []), const Locale('fr'));
    expect(
      resolveLocale(const [Locale('de'), Locale('ar', 'DZ')], const []),
      const Locale('ar'),
    );
  });
}
