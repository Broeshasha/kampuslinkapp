import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../data/notif_v2/notif_channels.dart';
import '../../data/notif_v2/notif_push.dart';
import '../../data/reminders/phone_power.dart';
import '../../ui/responsive.dart';
import '../reminders/notif_permission.dart';
import 'notif_strings.dart';

/// Why the app asks now (the ONLY moments, design 12): «Remind me» (Night
/// Battle), a study time chosen, a channel joined, a challenge sent.
enum NotifAskReason { nb, study, channel, challenge }

enum NotifAskStep {
  /// allowed (or not Android): nothing to ask
  none,

  /// our one-line reason sheet, then Android's dialog
  sheetThenSystem,

  /// asked enough: only a short message with a Settings button
  settings,
}

const notifAskCountKey = 'notif_v2_ask_count';
const notifAskAtKey = 'notif_v2_ask_at';
const notifBatteryHelpKey = 'notif_v2_battery_help_v1';

/// Re-ask at most once, and only 3+ days after the first ask. Pure, tested.
NotifAskStep notifAskStep({
  required bool? allowed,
  required int asks,
  required DateTime? lastAsk,
  required DateTime now,
}) {
  if (allowed != false) return NotifAskStep.none;
  if (asks <= 0) return NotifAskStep.sheetThenSystem;
  if (asks == 1 &&
      lastAsk != null &&
      now.difference(lastAsk) >= const Duration(days: 3)) {
    return NotifAskStep.sheetThenSystem;
  }
  return NotifAskStep.settings;
}

/// Budget brands whose battery manager stops pushes of a closed app
/// (founder list, Dec 2026). From Build.BRAND / MANUFACTURER (MainActivity
/// `fhemt/power` status).
const batteryHelpBrands = [
  'xiaomi',
  'redmi',
  'poco',
  'tecno',
  'infinix',
  'itel',
  'oppo',
  'realme',
  'vivo',
];

bool needsBatteryHelp(String brand) {
  final b = brand.toLowerCase();
  return batteryHelpBrands.any(b.contains);
}

/// The ask at a moment of value. true = notifications allowed now. Refused
/// or "Not now" = false (the caller keeps its switch OFF, like before).
/// Afterwards: the token is re-registered (permission may have changed) and
/// the battery help is shown once on the listed brands. Never throws.
Future<bool> askNotifAtMoment(
  BuildContext context,
  WidgetRef ref,
  NotifAskReason reason,
) async {
  if (!ref.read(notifV2Provider)) return ensureNotifPermission(context, ref);
  // everything from ref before the first await (the page may close)
  final p = ref.read(notifPermissionProvider);
  final prefs = ref.read(sharedPrefsProvider);
  final power = ref.read(phonePowerProvider);
  final syncToken = ref.read(notifTokenSyncProvider);
  final s = NotifStrings.of(context);
  final asks = prefs.getInt(notifAskCountKey) ?? 0;
  final at = prefs.getInt(notifAskAtKey);
  final allowed = await p.allowed();
  final step = notifAskStep(
    allowed: allowed,
    asks: asks,
    lastAsk: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
    now: DateTime.now(),
  );
  var ok = step == NotifAskStep.none;
  if (step == NotifAskStep.sheetThenSystem) {
    await prefs.setInt(notifAskCountKey, asks + 1);
    await prefs.setInt(notifAskAtKey, DateTime.now().millisecondsSinceEpoch);
    if (!context.mounted) return false;
    final yes = await showFSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => NotifReasonSheet(
        title: s.askTitle,
        why: asks == 0
            ? s.askWhy(reason.name)
            : '${s.askWhy(reason.name)}\n${s.askAgain}',
        allow: s.allow,
        notNow: s.notNow,
        onAnswer: (v) => Navigator.of(sheet).pop(v),
      ),
    );
    Analytics.log('notif_ask', {
      'reason': reason.name,
      'answer': yes == true ? 'allow' : 'not_now',
    });
    ok = yes == true && await p.request();
  } else if (step == NotifAskStep.settings && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        key: const ValueKey('notif-off'),
        duration: const Duration(seconds: 8),
        content: Text(s.refused),
        action: SnackBarAction(
          label: s.openSettings,
          onPressed: p.openSettings,
        ),
      ),
    );
  }
  if (step != NotifAskStep.none) {
    unawaited(syncToken()); // notif_perm may have changed
  }
  if (ok && context.mounted) await showBatteryHelpOnce(context, prefs, power);
  return ok;
}

/// Once per phone, only on the listed brands, only after notifications are
/// allowed: two simple steps + a button to the app's settings page.
Future<void> showBatteryHelpOnce(
  BuildContext context,
  SharedPreferences prefs,
  PhonePower power,
) async {
  if (prefs.getBool(notifBatteryHelpKey) == true) return;
  final st = await power.status();
  if (st == null || !needsBatteryHelp(st.brand)) return;
  await prefs.setBool(notifBatteryHelpKey, true);
  if (!context.mounted) return;
  final s = NotifStrings.of(context);
  await showFSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // small / budget phones, big fonts: the sheet scrolls instead of overflowing
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          key: const ValueKey('notif-battery'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s.batteryTitle,
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(s.batteryIntro),
              const SizedBox(height: 8),
              Text(s.batteryStep1),
              const SizedBox(height: 4),
              Text(s.batteryStep2),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  Navigator.of(sheet).pop();
                  unawaited(power.openAppSettings());
                },
                child: Text(s.openSettings),
              ),
              TextButton(
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(s.later),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class NotifReasonSheet extends StatelessWidget {
  const NotifReasonSheet({
    super.key,
    required this.title,
    required this.why,
    required this.allow,
    required this.notNow,
    required this.onAnswer,
  });

  final String title, why, allow, notNow;
  final void Function(bool) onAnswer;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Padding(
        key: const ValueKey('notif-reason'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.notifications_active_outlined, size: 36),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(why, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('notif-allow'),
              onPressed: () => onAnswer(true),
              child: Text(allow),
            ),
            TextButton(
              key: const ValueKey('notif-not-now'),
              onPressed: () => onAnswer(false),
              child: Text(notNow),
            ),
          ],
        ),
      ),
    ),
  );
}
