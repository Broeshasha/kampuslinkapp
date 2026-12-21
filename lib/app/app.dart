import '../core/diag/debug_error_banner.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/config/founder.dart' show founderToolsProvider;
import '../core/diag/frame_stats.dart' show SwipeFrames;
import '../core/device/device_class.dart';
import '../core/l10n/locale_controller.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_mode_controller.dart';
import '../data/shop/shop_providers.dart';
import '../l10n/app_localizations.dart';
import '../ui/fhemt/look.dart';
import '../ui/fhemt/motion.dart' show FhemtScrollBehavior;
import '../ui/offline_banner.dart';
import '../features/notif_v2/notif_banner.dart';
import 'router.dart';
import 'sync_triggers.dart';
import '../core/device/data_saver.dart';
import '../ui/fhemt/home/v2/subject_art.dart' show SubjectArt;

class KampusLinkApp extends ConsumerWidget {
  const KampusLinkApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeControllerProvider);
    final accent = ref.watch(themeAccentProvider);
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      // Android 12 stretch overscroll on every list (premium feel)
      scrollBehavior: const FhemtScrollBehavior(),
      theme: AppTheme.lightWith(accent),
      darkTheme: AppTheme.darkWith(accent),
      themeMode: ref.watch(themeModeProvider),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeListResolutionCallback: resolveLocale,
      builder: (context, child) => Consumer(
        builder: (context, ref, _) {
          // card swipe frame stats for /diag: founder account / debug only
          SwipeFrames.enabled = ref.watch(founderToolsProvider);
          final lite = ref.watch(liteLookProvider);
          // polish 6: lite chosen by hand (or by the server) also gets the
          // smaller picture memory (40 MB), not only phones found weak
          if (lite) applyLowEndLimits();
          // polish 8: data saver = the small chapter pictures
          SubjectArt.saveData = ref.watch(dataSaverProvider);
          return FhemtDeviceLite(
            lite: lite,
            child: SyncTriggers(
              // one small "Offline" strip for every page (tabs, lessons, games)
              child: OfflineFrame(
                child: DebugErrorBanner(
                  // Notifications V2: a push while the app is open = a small banner
                  child: NotifBannerHost(
                    child: UpdateGate(child: child ?? const SizedBox.shrink()),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
