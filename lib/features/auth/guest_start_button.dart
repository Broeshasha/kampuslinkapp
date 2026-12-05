import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/auth/guest_auth.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/logging/logger.dart';
import '../../ui/fhemt/fhemt_strings.dart';

/// The guest sign-up call may take this long before we say it failed.
const guestSignUpTimeout = Duration(seconds: 8);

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
/// anonymous + Turnstile). No Google here. Any failure shows a calm message,
/// the error code and "Try again" (never a silent failure or a long spinner).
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

  void _fail(String code, {bool offline = false}) {
    if (!mounted) return;
    Analytics.log('guest_failed', {'code': code});
    setState(() {
      _failed = code;
      _offline = offline;
    });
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
      final TurnstileAsker ask =
          widget.askToken ?? ref.read(turnstileAskerProvider);
      final TurnstileResult check = await ask(context);
      final token = check.token;
      if (token == null || token.isEmpty) {
        appLog.warn('guest: no captcha token (${check.error})');
        _fail('cf_${check.error ?? 'unknown'}');
        return;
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
          if (!_offline)
            Text(
              s.errorCode(failed),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: _busy ? null : _start,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(failed == null ? s.startNow : s.tryAgain),
        ),
      ],
    );
  }
}
