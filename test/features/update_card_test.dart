import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/app_config.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/pump_in_app.dart';

/// "New version" card (founder, 26 Dec): switch = app_config latest_build,
/// off by default, never blocks, closed = quiet for a week.
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> show(WidgetTester t, {required int latest, String lang = 'fr'}) async {
    await pumpInApp(
      t,
      ProviderScope(
        key: UniqueKey(), // = the app starts again
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          packageInfoProvider.overrideWith(
            (ref) async => PackageInfo(
              appName: 'Fhemt',
              packageName: 'com.kampuslink.kampuslink',
              version: '1.4.2',
              buildNumber: '23',
            ),
          ),
          versionConfigProvider.overrideWith((ref) async => VersionConfig(latest: latest)),
        ],
        child: const UpdateAvailableBanner(),
      ),
      locale: Locale(lang),
    );
    await t.pump();
  }

  final card = find.byIcon(Icons.system_update_rounded);

  testWidgets('off by default, off for the newest build', (t) async {
    for (final latest in [0, 22, 23]) {
      await show(t, latest: latest);
      expect(card, findsNothing, reason: '$latest');
    }
  });

  testWidgets('newer build on the store: one calm line in each language', (t) async {
    for (final (lang, text, action) in [
      ('ar', 'نسخة جديدة من فهمت جاهزة.', 'تحديث'),
      ('fr', 'Une nouvelle version de Fhemt est prête.', 'Mettre à jour'),
      ('en', 'A new version of Fhemt is ready.', 'Update'),
    ]) {
      await show(t, latest: 24, lang: lang);
      expect(find.text(text), findsOneWidget);
      expect(find.text(action), findsOneWidget);
    }
  });

  testWidgets('closed: stays away after a restart, back for a newer version', (t) async {
    await show(t, latest: 24);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pump();
    expect(card, findsNothing);
    await show(t, latest: 24);
    expect(card, findsNothing);
    await show(t, latest: 25);
    expect(card, findsOneWidget);
  });

  test('closed: quiet for 7 days', () async {
    final at = DateTime(2027, 1, 1);
    await prefs.setString('update_card_closed', '24|${at.toIso8601String()}');
    expect(updateCardClosed(prefs, 24, at.add(const Duration(days: 6))), isTrue);
    expect(updateCardClosed(prefs, 24, at.add(const Duration(days: 8))), isFalse);
    expect(updateCardClosed(prefs, 25, at), isFalse);
    await prefs.setString('update_card_closed', 'x');
    expect(updateCardClosed(prefs, 24, at), isFalse);
  });
}
