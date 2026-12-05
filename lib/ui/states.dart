import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/errors/app_failure.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../l10n/app_localizations.dart';
import 'fhemt/shell_strings.dart';
import 'max_width.dart';

/// Translated, friendly text for any failure.
String failureMessage(AppLocalizations l10n, AppFailure failure) =>
    switch (failure) {
      OfflineFailure() => l10n.errorOffline,
      UnauthenticatedFailure() => l10n.errorSession,
      OnboardingRequiredFailure() => l10n.errorSession,
      ForbiddenFailure() => l10n.errorForbidden,
      NotFoundFailure() => l10n.errorNotFound,
      RateLimitedFailure() => l10n.errorRateLimited,
      ValidationFailure(:final code) => '${l10n.errorUnknown} ($code)',
      ServerFailure() => l10n.errorServer,
      UnknownFailure(:final error) =>
        '${l10n.errorUnknown} (${error.runtimeType})',
    };

/// How long anything may spin before the student gets words and a button
/// (founder, build 15: "nothing may spin for more than ~5 s").
const slowLoading = Duration(seconds: 5);

/// The spinner appears only if loading takes longer than a moment, so
/// screens drawn from the phone never flash a loading ring. After
/// [slowAfter] it turns into a friendly message + «Try again» (the one
/// shared rule for every loading state of the app).
class LoadingView extends StatefulWidget {
  const LoadingView({super.key, this.onRetry, this.slowAfter = slowLoading});

  /// Starts the loading again (e.g. `ref.invalidate(...)`). Without it,
  /// «Try again» only waits once more.
  final VoidCallback? onRetry;
  final Duration slowAfter;

  @override
  State<LoadingView> createState() => _LoadingViewState();
}

class _LoadingViewState extends State<LoadingView> {
  Timer? _timer;
  Timer? _slowTimer;
  bool _show = false;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    _slowTimer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        setState(() => _show = true);
      }
    });
    _slowTimer = Timer(widget.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  void _retry() {
    setState(() {
      _slow = false;
      _show = true;
    });
    _start();
    widget.onRetry?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_slow) return SlowLoadingView(onRetry: _retry);
    return Center(
      child: _show
          ? CircularProgressIndicator(
              semanticsLabel: AppLocalizations.of(context).loading,
            )
          : const SizedBox.shrink(),
    );
  }
}

/// What a too-long loading becomes: calm words + «Try again».
class SlowLoadingView extends StatelessWidget {
  const SlowLoadingView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = ShellStrings.of(context);
    return _StateLayout(
      icon: Icons.hourglass_bottom_rounded,
      iconColor: context.kc.textSecondary,
      title: s.slowTitle,
      message: s.slowBody,
      action: FilledButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(s.tryAgain),
      ),
    );
  }
}

/// A skeleton (or any loading look) that obeys the same 5 s rule: [child]
/// while [loading], then [SlowLoadingView].
class SlowGuard extends StatefulWidget {
  const SlowGuard({
    super.key,
    required this.child,
    required this.onRetry,
    this.slowAfter = slowLoading,
    this.backBar = false,
  });

  final Widget child;
  final VoidCallback onRetry;
  final Duration slowAfter;

  /// The page has no app bar of its own while loading: give the message
  /// one (with the back arrow).
  final bool backBar;

  @override
  State<SlowGuard> createState() => _SlowGuardState();
}

class _SlowGuardState extends State<SlowGuard> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(widget.slowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_slow) return widget.child;
    final view = SlowLoadingView(
      onRetry: () {
        setState(() => _slow = false);
        _arm();
        widget.onRetry();
      },
    );
    return widget.backBar ? Scaffold(appBar: AppBar(), body: view) : view;
  }
}

/// For screens that draw their own "could not load" state: [builder] gets
/// `slow = true` once [waiting] has lasted [slowAfter]; `retry` starts the
/// wait again and calls [onRetry].
class SlowSwitch extends StatefulWidget {
  const SlowSwitch({
    super.key,
    required this.waiting,
    required this.onRetry,
    required this.builder,
    this.slowAfter = slowLoading,
  });

  final bool waiting;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, bool slow, VoidCallback retry)
  builder;
  final Duration slowAfter;

  @override
  State<SlowSwitch> createState() => _SlowSwitchState();
}

class _SlowSwitchState extends State<SlowSwitch> {
  Timer? _timer;
  bool _slow = false;

  void _sync() {
    if (widget.waiting) {
      _timer ??= Timer(widget.slowAfter, () {
        if (mounted) setState(() => _slow = true);
      });
    } else {
      _timer?.cancel();
      _timer = null;
      _slow = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SlowSwitch old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _retry() {
    _timer?.cancel();
    _timer = null;
    setState(() => _slow = false);
    _sync();
    widget.onRetry();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _slow && widget.waiting, _retry);
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final label = actionLabel;
    return _StateLayout(
      icon: icon,
      iconColor: context.kc.accentText,
      title: title,
      message: message,
      action: label != null && onAction != null
          ? FilledButton(onPressed: onAction, child: Text(label))
          : null,
    );
  }
}

class ErrorView extends StatefulWidget {
  const ErrorView({super.key, required this.failure, this.onRetry});

  final AppFailure failure;
  final VoidCallback? onRetry;

  @override
  State<ErrorView> createState() => _ErrorViewState();
}

class _ErrorViewState extends State<ErrorView> {
  Timer? _timer;
  int _attempt = 0;

  /// A server problem on a screen that can retry: it retries by itself.
  bool get _busy => widget.failure is ServerFailure && widget.onRetry != null;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(ErrorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _arm();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Waits a little longer each time (8 s up to 30 s) and a little differently
  /// on every phone, so a crowd of students never hits a recovering server
  /// at the same second.
  void _arm() {
    if (!_busy || (_timer?.isActive ?? false)) return;
    final seconds = min(8 + _attempt * 4, 30) + Random().nextInt(8);
    _timer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      _attempt++;
      widget.onRetry?.call();
      _arm();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final failure = widget.failure;
    final offline = failure is OfflineFailure;
    return _StateLayout(
      icon: offline
          ? Icons.cloud_off_outlined
          : _busy
          ? Icons.hourglass_top_rounded
          : Icons.error_outline,
      iconColor: offline
          ? kc.textSecondary
          : _busy
          ? kc.accentText
          : kc.warning,
      title: _busy ? l10n.errorServerBusyTitle : l10n.errorTitle,
      message: _busy ? l10n.errorServerBusyBody : failureMessage(l10n, failure),
      action: widget.onRetry == null
          ? null
          : FilledButton.icon(
              onPressed: widget.onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
    );
  }
}

class _StateLayout extends StatelessWidget {
  const _StateLayout({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = message;
    final button = action;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(KSpace.xl),
      child: MaxWidth(
        child: Column(
          children: [
            const SizedBox(height: KSpace.lg),
            Icon(icon, size: 56, color: iconColor),
            const SizedBox(height: KSpace.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (text != null) ...[
              const SizedBox(height: KSpace.sm),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.kc.textSecondary),
              ),
            ],
            if (button != null) ...[const SizedBox(height: KSpace.xl), button],
          ],
        ),
      ),
    );
  }
}
