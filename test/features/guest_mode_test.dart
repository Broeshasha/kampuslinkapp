import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/auth/guest_auth.dart';
import 'package:kampuslink/core/config/app_config.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/features/auth/guest_start_button.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class _Repo extends AuthRepository {
  _Repo() : super(null);
  final tokens = <String?>[];
  Object? fail;

  @override
  Future<void> signInAsGuest(String? captchaToken) async {
    if (fail != null) throw fail!;
    tokens.add(captchaToken);
  }
}

/// [captcha] = app_config guest_captcha. The Turnstile tests below are
/// the «on» path (old behaviour); the default since 9 Dec is off.
Widget _app(
  List overrides, {
  Future<TurnstileResult> Function(BuildContext)? ask,
  bool captcha = true,
}) => ProviderScope(
  overrides: [guestCaptchaProvider.overrideWithValue(captcha), ...overrides],
  child: MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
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
    expect(turnstileMessage('interactive'), isNull);
    // START (6 Dec): 8 s was too short on a 2 GB phone; still never endless
    expect(turnstileTimeout, const Duration(seconds: 25));
    expect(turnstileTokenLife, lessThan(const Duration(seconds: 300)));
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

  startTests();
}

/// The hidden background check, driven by the test.
class _Warm extends StatefulWidget {
  const _Warm(this.onResult, this.result);
  final ValueChanged<TurnstileResult> onResult;
  final Future<TurnstileResult> result;

  @override
  State<_Warm> createState() => _WarmState();
}

class _WarmState extends State<_Warm> {
  @override
  void initState() {
    super.initState();
    widget.result.then(widget.onResult);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void startTests() {
  testWidgets('guest_captcha off (default): no Turnstile, no warm-up, '
      'sign-in without a token', (t) async {
    final repo = _Repo();
    var asked = 0;
    var warmed = 0;
    await t.pumpWidget(
      _app(
        [
          isOnlineProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(repo),
          turnstileWarmBuilderProvider.overrideWithValue((onResult) {
            warmed++;
            return _Warm(onResult, Future.value(const TurnstileResult.ok('w')));
          }),
        ],
        ask: (_) async {
          asked++;
          return const TurnstileResult.ok('sheet');
        },
        captcha: false,
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, [null]);
    expect(asked, 0);
    expect(warmed, 0);
  });

  testWidgets('guest_captcha off: a captcha refusal shows no captcha code, '
      'Try again + Google', (t) async {
    final repo = _Repo()
      ..fail = const AuthException('x', code: 'captcha_failed');
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(repo),
      ], captcha: false),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest-failed')), findsOneWidget);
    expect(find.textContaining('captcha'), findsNothing);
    expect(find.textContaining('cf_'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  test('guest_captcha: missing / false = off, true = on', () {
    expect(const VersionConfig().guestCaptcha, isFalse);
    expect(VersionConfig.fromMap({}).guestCaptcha, isFalse);
    expect(VersionConfig.fromMap({'guest_captcha': false}).guestCaptcha, isFalse);
    expect(VersionConfig.fromMap({'guest_captcha': true}).guestCaptcha, isTrue);
    final back = VersionConfig.fromMap(
      VersionConfig.fromMap({'guest_captcha': true}).toMap(),
    );
    expect(back.guestCaptcha, isTrue, reason: 'the cached copy keeps it');
  });

  test('a background token is used once and only while fresh (290 s)', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final warm = c.read(turnstileWarmProvider.notifier);
    final t0 = DateTime(2026, 12, 6, 21);
    warm.finished(const TurnstileResult.ok('w'), now: t0);
    expect(warm.take(now: t0.add(const Duration(seconds: 291))), isNull);
    warm.finished(const TurnstileResult.ok('w2'), now: t0);
    expect(warm.take(now: t0.add(const Duration(seconds: 200))), 'w2');
    expect(warm.take(now: t0.add(const Duration(seconds: 201))), isNull);
  });

  testWidgets('pre-warm: the token from the background check is used, no '
      'sheet', (t) async {
    final repo = _Repo();
    var asked = 0;
    await t.pumpWidget(
      _app(
        [
          isOnlineProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(repo),
          turnstileWarmBuilderProvider.overrideWithValue(
            (onResult) =>
                _Warm(onResult, Future.value(const TurnstileResult.ok('warm1'))),
          ),
        ],
        ask: (_) async {
          asked++;
          return const TurnstileResult.ok('sheet');
        },
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['warm1']);
    expect(asked, 0);
  });

  testWidgets('pre-warm still running: calm "One moment", then its token', (
    t,
  ) async {
    final repo = _Repo();
    final slow = Completer<TurnstileResult>();
    var asked = 0;
    await t.pumpWidget(
      _app(
        [
          isOnlineProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(repo),
          turnstileWarmBuilderProvider.overrideWithValue(
            (onResult) => _Warm(onResult, slow.future),
          ),
        ],
        ask: (_) async {
          asked++;
          return const TurnstileResult.ok('sheet');
        },
      ),
    );
    await t.pump();
    await t.pump();
    await t.tap(find.text('Start'));
    await t.pump();
    expect(find.text('One moment…'), findsOneWidget);
    slow.complete(const TurnstileResult.ok('warm2'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['warm2']);
    expect(asked, 0);
  });

  testWidgets('one automatic retry: a timeout then a token = signed in with '
      'one tap', (t) async {
    final repo = _Repo();
    final answers = [
      const TurnstileResult.failed('timeout'),
      const TurnstileResult.ok('tok2'),
    ];
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(repo),
      ], ask: (_) async => answers.removeAt(0)),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['tok2']);
    expect(find.byKey(const ValueKey('guest-failed')), findsNothing);
  });

  testWidgets('two failures -> message, code, "Try again" and "Continue with '
      'Google" side by side', (t) async {
    final repo = _Repo();
    var asked = 0;
    await t.pumpWidget(
      _app([
        isOnlineProvider.overrideWithValue(true),
        authRepositoryProvider.overrideWithValue(repo),
      ], ask: (_) async {
        asked++;
        return const TurnstileResult.failed('timeout');
      }),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(asked, 2, reason: 'one automatic retry, not more');
    expect(find.text('Code: cf_timeout'), findsOneWidget);
    final row = find.byKey(const ValueKey('guest-retry-row'));
    expect(
      find.descendant(of: row, matching: find.text('Try again')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Continue with Google')),
      findsOneWidget,
    );
    final a = t.getCenter(find.text('Try again'));
    final b = t.getCenter(find.text('Continue with Google'));
    expect((a.dy - b.dy).abs(), lessThan(30), reason: 'side by side');
    expect(t.getSize(find.byKey(const ValueKey('guest-start'))).height,
        greaterThanOrEqualTo(40));
  });

  testWidgets('background check needs a tap -> the visible check is used', (
    t,
  ) async {
    final repo = _Repo();
    var asked = 0;
    await t.pumpWidget(
      _app(
        [
          isOnlineProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(repo),
          turnstileWarmBuilderProvider.overrideWithValue(
            (onResult) => _Warm(
              onResult,
              Future.value(const TurnstileResult.failed('interactive')),
            ),
          ),
        ],
        ask: (_) async {
          asked++;
          return const TurnstileResult.ok('sheet');
        },
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(repo.tokens, ['sheet']);
    expect(asked, 1);
  });
}

class _HangingRepo extends AuthRepository {
  _HangingRepo(this._wait) : super(null);
  final Future<void> _wait;

  @override
  Future<void> signInAsGuest(String? captchaToken) => _wait;
}
