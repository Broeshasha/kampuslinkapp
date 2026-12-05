import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/auth/guest_auth.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/logging/logger.dart';
import '../../ui/fhemt/fhemt_strings.dart';

/// "Start without an account" under the Google button. Hidden unless
/// anonymous sign-ins are ON in Supabase (the guest launch switch).
class GuestStartButton extends ConsumerStatefulWidget {
  const GuestStartButton({super.key, this.askToken});

  /// Test seam; the app uses the Turnstile sheet.
  final Future<String?> Function(BuildContext context)? askToken;

  @override
  ConsumerState<GuestStartButton> createState() => _GuestStartButtonState();
}

class _GuestStartButtonState extends ConsumerState<GuestStartButton> {
  bool _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _start() async {
    final s = FhemtStrings.of(context);
    if (!ref.read(isOnlineProvider)) {
      _say(s.connectOnce); // the first start needs internet once
      return;
    }
    setState(() => _busy = true);
    try {
      final token = await (widget.askToken ?? askTurnstileToken)(context);
      if (token == null || token.isEmpty) {
        _say(s.guestFailed);
        return;
      }
      await ref.read(authRepositoryProvider).signInAsGuest(token);
      Analytics.log('guest_created');
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'guest sign-in');
      _say(s.guestFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(guestAvailableProvider).value ?? false;
    if (!on) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextButton(
        onPressed: _busy ? null : _start,
        child: Text(FhemtStrings.of(context).startAsGuest),
      ),
    );
  }
}
