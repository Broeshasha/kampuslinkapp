import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/auth/guest_auth.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/features/auth/guest_start_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class _Repo extends AuthRepository {
  _Repo() : super(null);
  final tokens = <String>[];

  @override
  Future<void> signInAsGuest(String captchaToken) async =>
      tokens.add(captchaToken);
}

Widget _app(List overrides, {Future<String?> Function(BuildContext)? ask}) =>
    ProviderScope(
      overrides: [...overrides],
      child: MaterialApp(
        locale: const Locale('en'),
        home: Scaffold(body: GuestStartButton(askToken: ask)),
      ),
    );

void main() {
  test('guest switch = Supabase anonymous_users setting', () {
    expect(guestsOnFromSettings({'external': {'anonymous_users': true}}), isTrue);
    expect(guestsOnFromSettings({'external': {'anonymous_users': false}}), isFalse);
    expect(guestsOnFromSettings({'external': {}}), isFalse);
    expect(guestsOnFromSettings(null), isFalse);
  });

  test('Turnstile page carries the public site key', () {
    final html = turnstileHtml(turnstileSiteKey);
    expect(html, contains(turnstileSiteKey));
    expect(html, contains('challenges.cloudflare.com/turnstile'));
  });

  test('AuthView keeps the guest flag', () {
    const g = AuthView.user('u1', isGuest: true);
    expect(g.isGuest, isTrue);
    expect(g == const AuthView.user('u1'), isFalse);
    expect(AuthView.signedOut.isGuest, isFalse);
  });

  test('"already exists" from Supabase = Google taken', () {
    expect(isGoogleTaken(const AuthException('x', code: 'identity_already_exists')), isTrue);
    expect(isGoogleTaken(const AuthException('Identity is already linked to another user')), isTrue);
    expect(isGoogleTaken(const AuthException('network', code: 'unexpected_failure')), isFalse);
  });

  testWidgets('switch OFF: no guest button (Google only, as today)', (t) async {
    await t.pumpWidget(_app([
      guestAvailableProvider.overrideWith((ref) async => false),
    ]));
    await t.pumpAndSettle();
    expect(find.text('Start without an account'), findsNothing);
  });

  testWidgets('offline: "connect once to start", no sign-in', (t) async {
    final repo = _Repo();
    await t.pumpWidget(_app([
      guestAvailableProvider.overrideWith((ref) async => true),
      isOnlineProvider.overrideWithValue(false),
      authRepositoryProvider.overrideWithValue(repo),
    ]));
    await t.pumpAndSettle();
    await t.tap(find.text('Start without an account'));
    await t.pumpAndSettle();
    expect(find.text('Connect to the internet once to start.'), findsOneWidget);
    expect(repo.tokens, isEmpty);
  });

  testWidgets('Turnstile token -> guest sign-in; no token -> calm message', (t) async {
    final repo = _Repo();
    String? next = 'tok123';
    await t.pumpWidget(_app([
      guestAvailableProvider.overrideWith((ref) async => true),
      isOnlineProvider.overrideWithValue(true),
      authRepositoryProvider.overrideWithValue(repo),
    ], ask: (_) async => next));
    await t.pumpAndSettle();
    await t.tap(find.text('Start without an account'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok123']);

    next = null;
    await t.tap(find.text('Start without an account'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok123']);
    expect(find.text("Couldn't start right now. Try again or use Google."), findsOneWidget);
  });
}
