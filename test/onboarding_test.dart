import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/auth/guest_auth.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/logging/logger.dart' show appLog;
import 'package:kampuslink/features/auth/guest_start_button.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/features/profile/language_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/pump_app.dart';

/// The whole app on the first screen, with a Turnstile check that fails.
Future<void> _pumpFirstScreenFailing(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        onboardingStatusProvider.overrideWithValue(OnboardingStatus.needed),
        turnstileAskerProvider.overrideWithValue(
          (_) async => const TurnstileResult.failed('timeout'),
        ),
      ],
      child: const KampusLinkApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// Test switch: "signed in" (Google answered).
class _Signed extends Notifier<bool> {
  @override
  bool build() => false;
  void signIn() => state = true;
}

final _signed = NotifierProvider<_Signed, bool>(_Signed.new);

void main() {
  testWidgets('a new student starts on Welcome and can switch language', (
    tester,
  ) async {
    await pumpApp(tester, onboardingDone: false);
    expect(find.text('Study smarter. Even offline.'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    final dir = Directionality.of(tester.element(find.byType(LanguagePicker)));
    expect(dir, TextDirection.rtl);
  });

  testWidgets('first screen: no Google at all, one small sign-in link', (
    tester,
  ) async {
    await pumpApp(tester, onboardingDone: false);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.text('Already have an account? Sign in'), findsOneWidget);
  });

  testWidgets('the sign-in link opens the sign-in screen, Back returns', (
    tester,
  ) async {
    await pumpApp(tester, onboardingDone: false);
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
    // the red strip of debug builds (a log line of another test) lies over Back
    appLog.lastProblem.value = null;
    await tester.pump();
    await tester.tap(find.byType(BackButtonIcon));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);
  });

  testWidgets('guest start fails -> message + Try again + the sign-in link', (
    tester,
  ) async {
    await _pumpFirstScreenFailing(tester);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "We couldn't start right now. Check your internet and try again.",
      ),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Already have an account? Sign in'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // START (founder 6 Dec): after a failure Google is offered next to
    // "Try again" (the first screen itself still has no Google)
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('onboarding fits a tiny phone at 1.5x text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpFirstScreenFailing(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // after a failure the button area may scroll on this tiny phone
    await tester.ensureVisible(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 1.4.0 student signs in -> Home with progress, no onboarding', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          connectivityProvider.overrideWith((ref) => Stream.value(true)),
          isSignedInProvider.overrideWith((ref) => ref.watch(_signed)),
          // get_me says onboarding_version 1 once signed in (old account)
          onboardingStatusProvider.overrideWith(
            (ref) => ref.watch(_signed)
                ? OnboardingStatus.done
                : OnboardingStatus.needed,
          ),
        ],
        child: const KampusLinkApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.text('Welcome back')),
    );
    container.read(_signed.notifier).signIn();
    // Home keeps loading spinners (no backend in tests): pump, don't settle
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Welcome back'), findsNothing);
    expect(find.text('Start'), findsNothing);
    final router = container.read(routerProvider);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
  });
}
