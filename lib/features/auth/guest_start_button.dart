import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/auth/guest_auth.dart';
import '../../core/config/app_config.dart' show guestCaptchaProvider;
import '../../core/connectivity/connectivity.dart';
import '../../core/logging/logger.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import 'google_sign_in_button.dart';

/// The guest sign-up call may take this long before we say it failed
/// (6 Dec: 8 s -> 15 s, a 2 GB phone at its first start is slow).
const guestSignUpTimeout = Duration(seconds: 15);

typedef TurnstileAsker = Future<TurnstileResult> Function(BuildContext context);

/// The Turnstile check (a WebView sheet). Tests replace it.
final turnstileAskerProvider = Provider<TurnstileAsker>(
  (ref) => askTurnstileToken,
);

/// Supabase / network error -> short code shown small under the message
/// (e.g. captcha_failed, anonymous_provider_disabled, timeout).
String guestErrorCode(Object error) {
  if (error is TimeoutException) return 'timeout';
  if (error is AuthException) {
    return error.code ?? 'auth_${error.statusCode ?? '?'}';
  }
  return 'network';
}

/// First screen's main button «ابدأ» (Start): a guest account (Supabase
/// anonymous; + Turnstile only when app_config guest_captcha = true).
///
/// 9 Dec (founder): CAPTCHA is OFF in Supabase. With guest_captcha off (the
/// default, also offline / key missing): no pre-warm, no WebView, no token,
/// no captcha code on screen. The Turnstile path below is kept for «on». Any failure shows a calm message, the error code,
/// "Try again" and "Continue with Google" side by side (never a silent
/// failure or a long spinner).
///
/// START (founder 6 Dec, Villaon V30): the Turnstile check starts hidden in
/// the background as soon as this screen opens; «Start» uses that token
/// when it is ready (or waits for it calmly), else the visible check, with
/// one automatic retry.
class GuestStartButton extends ConsumerStatefulWidget {
  const GuestStartButton({super.key, this.askToken});

  /// Test seam; the app uses the Turnstile sheet.
  final TurnstileAsker? askToken;

  @override
  ConsumerState<GuestStartButton> createState() => _GuestStartButtonState();
}

class _GuestStartButtonState extends ConsumerState<GuestStartButton> {
  bool _busy = false;

  /// null = no failure; '' = failure without a code (offline).
  String? _failed;
  bool _offline = false;

  /// The hidden background check (a new key = a new check).
  int _warmRun = 0;
  bool _warming = false;
  Timer? _rewarm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _warm());
  }

  @override
  void dispose() {
    _rewarm?.cancel();
    super.dispose();
  }

  /// Starts the hidden check (nothing on screen, no one waits on it).
  void _warm() {
    if (!mounted || _warming || _busy) return;
    if (!ref.read(guestCaptchaProvider)) return;
    if (ref.read(turnstileWarmBuilderProvider) == null) return;
    if (!ref.read(isOnlineProvider)) return;
    if (ref.read(turnstileWarmProvider).freshAt(DateTime.now())) return;
    ref.read(turnstileWarmProvider.notifier).started();
    setState(() {
      _warming = true;
      _warmRun++;
    });
  }

  void _onWarm(TurnstileResult r) {
    ref.read(turnstileWarmProvider.notifier).finished(r);
    if (!mounted) return;
    // the WebView goes away (memory on a 2 GB phone)
    setState(() => _warming = false);
    if (r.token != null) {
      // not used in time: a new one just before this one expires
      _rewarm?.cancel();
      _rewarm = Timer(turnstileTokenLife - const Duration(seconds: 10), _warm);
    }
  }

  void _fail(String code, {bool offline = false}) {
    if (!mounted) return;
    Analytics.log('guest_failed', {'code': code});
    setState(() {
      _failed = code;
      _offline = offline;
    });
  }

  /// The ready background token, or the visible check (+ 1 automatic retry).
  Future<TurnstileResult> _token(TurnstileAsker ask) async {
    final warm = ref.read(turnstileWarmProvider.notifier);
    final warmWasRunning = ref.read(turnstileWarmProvider).running;
    final ready = await warm.waitAndTake(turnstileTimeout);
    if (ready != null) return TurnstileResult.ok(ready);
    if (!mounted) return const TurnstileResult.failed('closed');
    // a background check that timed out counts as the first try
    var tries = warmWasRunning ? 1 : 2;
    while (true) {
      final r = await ask(context);
      tries--;
      final ok = r.token != null && r.token!.isNotEmpty;
      if (ok || r.error == 'closed' || tries == 0 || !mounted) return r;
      appLog.warn('guest: check failed (${r.error}), trying once more');
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    if (!ref.read(isOnlineProvider)) {
      _fail('offline', offline: true); // the first start needs internet once
      return;
    }
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      String? token;
      if (ref.read(guestCaptchaProvider)) {
        final TurnstileAsker ask =
            widget.askToken ?? ref.read(turnstileAskerProvider);
        final TurnstileResult check = await _token(ask);
        token = check.token;
        if (token == null || token.isEmpty) {
          appLog.warn('guest: no captcha token (${check.error})');
          _fail('cf_${check.error ?? 'unknown'}');
          return;
        }
      }
      await ref
          .read(authRepositoryProvider)
          .signInAsGuest(token)
          .timeout(guestSignUpTimeout);
      Analytics.log('guest_created');
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'guest sign-in');
      _fail(guestErrorCode(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final theme = Theme.of(context);
    final failed = _failed;
    final captcha = ref.watch(guestCaptchaProvider);
    // the switch arrives after the first frame (app_config is slow at a
    // cold start): warm up then
    ref.listen(guestCaptchaProvider, (_, on) {
      if (on) _warm();
    });
    final warmBuilder = captcha ? ref.watch(turnstileWarmBuilderProvider) : null;
    // captcha off: a captcha code (Supabase still asking) is never shown
    final showCode =
        failed != null &&
        (captcha || !(failed.startsWith('cf_') || failed.contains('captcha')));
    final start = FilledButton(
      key: const ValueKey('guest-start'),
      onPressed: _busy ? null : _start,
      child: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(failed == null ? s.startNow : s.tryAgain),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (failed != null) ...[
          Text(
            _offline ? s.connectOnce : s.startFailed,
            key: const ValueKey('guest-failed'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.error),
          ),
          if (!_offline && showCode)
            Text(
              s.errorCode(failed),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 8),
        ],
        // after a real failure: "Try again" and Google side by side
        if (failed != null && !_offline && !_busy)
          LayoutBuilder(
            // side by side when both labels fit; a tiny phone with big
            // text stacks them (never an overflow)
            builder: (context, box) =>
                box.maxWidth / 2 >=
                    MediaQuery.textScalerOf(context).scale(140)
                ? Row(
                    key: const ValueKey('guest-retry-row'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: start),
                      const SizedBox(width: 8),
                      const Expanded(child: GoogleSignInButton()),
                    ],
                  )
                : Column(
                    key: const ValueKey('guest-retry-row'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      start,
                      const SizedBox(height: 8),
                      const GoogleSignInButton(),
                    ],
                  ),
          )
        else
          start,
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              s.oneMoment,
              key: const ValueKey('guest-one-moment'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        // the hidden background check: 1 x 1, not tappable, not read aloud
        if (_warming && warmBuilder != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: SizedBox(
                  width: 1,
                  height: 1,
                  child: KeyedSubtree(
                    key: ValueKey('warm-$_warmRun'),
                    child: warmBuilder(_onWarm),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
