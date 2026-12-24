import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/notif_v2/notif_push.dart';
import 'notif_strings.dart';

/// A push that arrives while the app is open: Android shows nothing, so a
/// small banner at the top for 6 s («Open» = the push's screen; ✕ = the
/// `dismissed` event). Never a system notification.
class NotifBannerHost extends ConsumerStatefulWidget {
  const NotifBannerHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotifBannerHost> createState() => _NotifBannerHostState();
}

class _NotifBannerHostState extends ConsumerState<NotifBannerHost> {
  NotifBannerData? _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    notifBanner.addListener(_changed);
  }

  void _changed() {
    final b = notifBanner.value;
    if (b == null || !mounted) return;
    notifBanner.value = null;
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _shown = null);
    });
    setState(() => _shown = b);
  }

  @override
  void dispose() {
    notifBanner.removeListener(_changed);
    _hide?.cancel();
    super.dispose();
  }

  void _open(NotifBannerData b) {
    _hide?.cancel();
    setState(() => _shown = null);
    unawaited(handleNotifOpen(b.data, ref.read(sharedPrefsProvider), ref.read(notifEventsProvider)));
  }

  void _dismiss(NotifBannerData b) {
    _hide?.cancel();
    setState(() => _shown = null);
    unawaited(ref.read(notifEventsProvider).add('dismissed', sid: b.data['sid']?.toString()));
  }

  @override
  Widget build(BuildContext context) {
    // always the same Stack: showing / hiding the banner must not rebuild
    // the whole app under it
    final b = _shown;
    return Stack(
      fit: StackFit.passthrough,
      children: [widget.child, if (b != null) _banner(context, b)],
    );
  }

  Widget _banner(BuildContext context, NotifBannerData b) {
    final s = NotifStrings.of(context);
    final theme = Theme.of(context);
    final route = notifRouteFrom(b.data);
    return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Material(
                key: const ValueKey('notif-banner'),
                elevation: 6,
                borderRadius: BorderRadius.circular(16),
                color: theme.colorScheme.surfaceContainerHigh,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: route == null ? null : () => _open(b),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 4, 10),
                    child: Row(
                      children: [
                        const Icon(Icons.notifications_active_outlined),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                              if (b.body.isNotEmpty)
                                Text(b.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (route != null)
                          TextButton(
                            key: const ValueKey('notif-banner-open'),
                            onPressed: () => _open(b),
                            child: Text(s.open),
                          ),
                        IconButton(
                          key: const ValueKey('notif-banner-close'),
                          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => _dismiss(b),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
  }
}
