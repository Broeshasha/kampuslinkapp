import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/connectivity/connectivity.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../l10n/app_localizations.dart';

/// Small, calm "you're offline" strip. Collapses to nothing when online.
/// Shown ONCE for the whole app (see [OfflineFrame]): every tab, lessons,
/// games, Daily 5, channels, Night Battle, onboarding.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(isOnlineProvider);
    final kc = context.kc;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: reduceMotion ? Duration.zero : KMotion.normal,
      curve: KMotion.curve,
      alignment: Alignment.bottomCenter,
      child: online
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Material(
                color: kc.surfaceRaised,
                child: SafeArea(
                  top: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: KSpace.lg,
                      vertical: KSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: kc.warning.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          size: 16,
                          color: kc.warning,
                        ),
                        const SizedBox(width: KSpace.sm),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context).offlineBanner,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kc.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// The whole app above the [OfflineBanner] (MaterialApp.builder). While
/// the strip shows, it owns the bottom safe area, so pages do not leave a
/// second gap for it. Hidden while the keyboard is open (typing).
class OfflineFrame extends ConsumerWidget {
  const OfflineFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final strip = !ref.watch(isOnlineProvider) && !typing;
    return Column(
      children: [
        Expanded(
          // same widget tree online and offline: pages keep their state
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: strip,
            child: child,
          ),
        ),
        if (!typing) const OfflineBanner(),
      ],
    );
  }
}
