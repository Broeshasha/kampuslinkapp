// Founder 9 Dec: from Home, Back (phone or browser) must never land on onboarding again.
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/onboarding/onboarding_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_auth.dart';

Future<(AppDatabase, ProviderContainer)> _pump(
  WidgetTester tester, {
  required bool finished,
}) async {
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  SharedPreferences.setMockInitialValues(
    finished ? {'onboarding_v1_done:u1': true} : {},
  );
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith((ref) => Stream.value(false)),
        appDatabaseProvider.overrideWithValue(db),
        authGatewayProvider.overrideWithValue(FakeAuthGateway(expiredUser)),
      ],
      child: const KampusLinkApp(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Router<Object>)),
  );
  return (db, container);
}

Future<void> _end(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(db.close);
}

void main() {
  testWidgets('finished student: going back to /onboarding lands on Home', (
    tester,
  ) async {
    final (db, container) = await _pump(tester, finished: true);
    final router = container.read(routerProvider);
    router.go('/onboarding'); // = the browser's Back to the old page
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(OnboardingPage), findsNothing);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
    await _end(tester, db);
  });

  testWidgets('a student who has not finished still sees onboarding', (
    tester,
  ) async {
    final (db, container) = await _pump(tester, finished: false);
    final router = container.read(routerProvider);
    router.go('/onboarding');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(OnboardingPage), findsOneWidget);
    await _end(tester, db);
  });
}
