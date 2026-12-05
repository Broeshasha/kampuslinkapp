import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/auth/guest_auth.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/features/auth/guest_start_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class _Repo extends AuthRepository {
  _Repo() : super(null);
  final tokens = <String>[];
  Object? fail;

  @override
  Future<void> signInAsGuest(String captchaToken) async {
    if (fail != null) throw fail!;
    tokens.add(captchaToken);
  }
}

Widget _app(
  List overrides, {
  Future<TurnstileResult> Function(BuildContext)? ask,
}) => ProviderScope(
  overrides: [...overrides],
  child: MaterialApp(
    locale: const Locale('en'),
    home: Scaffold(body: GuestStartButton(askToken: ask)),
  ),
);

void main() {
  test('guest switch = Supabase anonymous_users setting', () {
    expect(
      guestsOnFromSettings({
        'external': {'anonymous_users': true},
      }),
      isTrue,
    );
    expect(
      guestsOnFromSettings({
        'external': {'anonymous_users': false},
      }),
      isFalse,
    );
    expect(guestsOnFromSettings({'external': {}}), isFalse);
    expect(guestsOnFromSettings(null), isFalse);
  });

  test('Turnstile page carries the public site key', () {
    final html = turnstileHtml(turnstileSiteKey);
    expect(html, contains(turnstileSiteKey));
    expect(html, contains('challenges.cloudflare.com/turnstile'));
  });

  test('Turnstile page reports errors with their code, never hangs', () {
    final html = turnstileHtml(turnstileSiteKey);
    expect(html, contains("'error-callback'"));
    expect(html, contains("'timeout-callback'"));
    expect(html, contains("onerror=\"say('error:script')\""));
    expect(turnstileMessage('ok:abc')?.token, 'abc');
    expect(turnstileMessage('error:110200')?.error, '110200');
    expect(turnstileMessage('error:')?.error, 'unknown');
    expect(turnstileMessage('interactive'), isNull);
    expect(turnstileTimeout, lessThanOrEqualTo(const Duration(seconds: 10)));
  });

  test('guest error codes', () {
    expect(guestErrorCode(TimeoutException('x')), 'timeout');
    expect(
      guestErrorCode(const AuthException('x', code: 'captcha_failed')),
      'captcha_failed',
    );
    expect(guestErrorCode(Exception('dns')), 'network');
  });

  test('AuthView keeps the guest flag', () {
    const g = AuthView.user('u1', isGuest: true);
    expect(g.isGuest, isTrue);
    expect(g == const AuthView.user('u1'), isFalse);
    expect(AuthView.signedOut.isGuest, isFalse);
  });

  test('"already exists" from Supabase = Google taken', () {
    expect(
      isGoogleTaken(const AuthException('x', code: 'identity_already_exists')),
      isTrue,
    );
    expect(
      isGoogleTaken(
        const AuthException('Identity is already linked to another user'),
      ),
      isTrue,
    );
    expect(
      isGoogleTaken(const AuthException('network', code: 'unexpected_failure')),
      isFalse,
    );
  });

  testWidgets('offline: "connect once to start", no sign-in', (t) async {
    final repo = _Repo();
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(false),
        authRepositoryProvider.overrideWithValue(repo),
      ]),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(find.text('Connect to the internet once to start.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(repo.tokens, isEmpty);
  });

  testWidgets('Turnstile token -> guest sign-in; no token -> message, code, '
      'Try again', (t) async {
    final repo = _Repo();
    TurnstileResult next = const TurnstileResult.ok('tok123');
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(repo),
      ], ask: (_) async => next),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok123']);
    expect(find.byKey(const ValueKey('guest-failed')), findsNothing);

    next = const TurnstileResult.failed('110200');
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok123']);
    expect(
      find.text(
        "We couldn't start right now. Check your internet and try again.",
      ),
      findsOneWidget,
    );
    expect(find.text('Code: cf_110200'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    // Try again works and the message goes away
    next = const TurnstileResult.ok('tok456');
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok123', 'tok456']);
    expect(find.byKey(const ValueKey('guest-failed')), findsNothing);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets(
    'server refuses (guests off / captcha) -> message with its code',
    (t) async {
      final repo = _Repo()
        ..fail = const AuthException('x', code: 'anonymous_provider_disabled');
      await t.pumpWidget(
        _app([
          isOnlineProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(repo),
        ], ask: (_) async => const TurnstileResult.ok('tok')),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Start'));
      await t.pumpAndSettle();
      expect(find.text('Code: anonymous_provider_disabled'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    },
  );

  testWidgets('a hanging server call stops after the time limit', (t) async {
    final never = Completer<void>();
    final repo = _HangingRepo(never.future);
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(repo),
      ], ask: (_) async => const TurnstileResult.ok('tok')),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.pump(guestSignUpTimeout + const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('Code: timeout'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

class _HangingRepo extends AuthRepository {
  _HangingRepo(this._wait) : super(null);
  final Future<void> _wait;

  @override
  Future<void> signInAsGuest(String captchaToken) => _wait;
}
