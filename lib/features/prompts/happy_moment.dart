import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/open_link.dart';
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../../data/notif_v2/notif_prefs.dart';
import '../../data/notif_v2/notif_push.dart' show notifTokenSyncProvider;
import '../../data/prompts/prompts.dart';
import '../../data/reminders/ramadan.dart' show shownReminderTime;
import '../../data/reminders/reminder_controller.dart';
import '../../data/reminders/reminder_state.dart' show everyDay;
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart';
import '../notif_v2/notif_ask.dart' show NotifReasonSheet, NotifRequest, requestNotifCounted;
import '../notif_v2/notif_strings.dart';
import '../reminders/notif_permission.dart';

/// The reminder time offered when the student never chose one (SQL 194).
const defaultReminderTime = '18:30';

/// A calm second after the win: at most ONE small sheet.
///
/// 1. notifications not allowed yet -> «Tu veux un rappel demain à 18:30 ?»
///    (the first Daily 5 whatever the score, later only when [happy]);
/// 2. else, [happy] only -> the Telegram channel.
///
/// [happy] = Daily 5 with 4/5 or more, a streak milestone, a Night Battle
/// top 3. Never at app start, never over another sheet, never twice in a
/// session. The rules and counters: [Prompts]. Never throws.
///
/// true = a sheet was shown.
Future<bool> maybePromptAfterWin(BuildContext context, WidgetRef ref, {required bool happy}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    if (PromptSession.usedAt(DateTime.now()) || !ref.read(isSignedInProvider)) return false;
    final prompts = ref.read(promptsProvider);
    final permission = ref.read(notifPermissionProvider);
    final v2 = ref.read(notifV2Provider);
    // on top of a sheet / another page: not now
    bool free() => context.mounted && (ModalRoute.of(context)?.isCurrent ?? true);
    final allowed = await permission.allowed();
    if (allowed == true) await prompts.setBlocked(false);
    if (!free()) return false;
    if (v2 && allowed == false && !prompts.blocked && (happy || prompts.shown(PromptKind.notifSheet) == 0)) {
      final c = await prompts.claim(PromptKind.notifSheet);
      if (!free()) return false;
      if (c.show && context.mounted) {
        PromptSession.use(DateTime.now());
        await _notifSheet(context, ref, prompts, permission);
        return true;
      }
    }
    if (!happy) return false;
    final c = await prompts.claim(PromptKind.telegram);
    if (!c.show || c.url == null || !free() || !context.mounted) return false;
    PromptSession.use(DateTime.now());
    await _telegramSheet(context, prompts, c.url!);
    return true;
  } catch (e, st) {
    appLog.error(e, st, reason: 'happy moment');
  }
  return false;
}

Future<void> _notifSheet(
  BuildContext context,
  WidgetRef ref,
  Prompts prompts,
  NotifPermission permission,
) async {
  // everything from ref before the first await (the page may close)
  final prefs = ref.read(sharedPrefsProvider);
  final notif = ref.read(notifPrefsProvider.notifier);
  final settings = ref.read(notifPrefsProvider);
  final reminders = ref.read(reminderControllerProvider.notifier);
  final syncToken = ref.read(notifTokenSyncProvider);
  final s = NotifStrings.of(context);
  final time = settings.studyTime ?? defaultReminderTime;
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  final yes = await _ask(
    context,
    key: const ValueKey('prompt-notif'),
    icon: Icons.notifications_active_outlined,
    title: s.tomorrowAsk(shownReminderTime(time, prefs, tomorrow)),
    yes: s.yes,
    later: s.later,
  );
  var ok = false;
  if (yes) {
    // only now Android's own popup
    final r = await requestNotifCounted(prompts, prefs, permission);
    ok = r == NotifRequest.allowed;
    // the student said yes but Android will not ask any more: its page
    if (r == NotifRequest.blocked) await permission.openSettings();
    if (r != NotifRequest.refused) {
      await reminders.updateSettings(enabled: true, time: time, days: everyDay);
      if (settings.studyTime == null) await notif.setStudyTime(time);
      if (!settings.study) await notif.setSwitch('study', true);
      if (settings.pausedAt(DateTime.now())) await notif.pauseWeek(false);
    }
    unawaited(syncToken()); // notif_perm may have changed
  }
  Analytics.log('prompt', {'kind': 'notif_sheet', 'answer': ok ? 'accepted' : 'refused'});
  await prompts.answer(PromptKind.notifSheet, ok);
}

Future<void> _telegramSheet(BuildContext context, Prompts prompts, String url) async {
  final s = NotifStrings.of(context);
  final yes = await _ask(
    context,
    key: const ValueKey('prompt-telegram'),
    icon: Icons.send_rounded,
    title: s.telegramAsk,
    yes: s.join,
    later: s.later,
  );
  // not counted as joined when nothing could open the link
  final ok = yes && await openLink(Uri.parse(url));
  Analytics.log('prompt', {'kind': 'telegram', 'answer': ok ? 'accepted' : 'refused'});
  await prompts.answer(PromptKind.telegram, ok);
}

Future<bool> _ask(
  BuildContext context, {
  required Key key,
  required IconData icon,
  required String title,
  required String yes,
  required String later,
}) async =>
    await showFSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => NotifReasonSheet(
        key: key,
        icon: icon,
        title: title,
        allow: yes,
        notNow: later,
        onAnswer: (v) => Navigator.of(sheet).pop(v),
      ),
    ) ??
    false;

/// Home: «Active les rappels», only for a student whose Android no longer
/// shows the popup. Opens the phone's notification page for Fhemt. Max once
/// every 3 days, 5 times in all; gone as soon as notifications are allowed.
class NotifOffCard extends ConsumerStatefulWidget {
  const NotifOffCard({super.key});

  @override
  ConsumerState<NotifOffCard> createState() => _NotifOffCardState();
}

class _NotifOffCardState extends ConsumerState<NotifOffCard> with WidgetsBindingObserver {
  bool _show = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    if (_busy || !mounted || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (!ref.read(notifV2Provider) || !ref.read(isSignedInProvider)) return;
    _busy = true;
    try {
      final prompts = ref.read(promptsProvider);
      final allowed = await ref.read(notifPermissionProvider).allowed();
      if (allowed != false) {
        await prompts.setBlocked(false);
        if (_show) {
          unawaited(prompts.answer(PromptKind.notifCard, true));
          if (mounted) setState(() => _show = false);
        }
        return;
      }
      if (_show || !prompts.blocked) return;
      final c = await prompts.claim(PromptKind.notifCard);
      if (mounted && c.show) setState(() => _show = true);
    } catch (e, st) {
      appLog.error(e, st, reason: 'reminders card');
    } finally {
      _busy = false;
    }
  }

  void _close() {
    unawaited(ref.read(promptsProvider).answer(PromptKind.notifCard, false));
    setState(() => _show = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final fc = context.fc;
    final s = NotifStrings.of(context);
    return Padding(
      key: const ValueKey('notif-off-card'),
      padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.card),
          onTap: () => unawaited(ref.read(notifPermissionProvider).openSettings()),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(KSpace.md, KSpace.xs, 0, KSpace.xs),
            child: Row(
              children: [
                Icon(Icons.notifications_off_outlined, color: fc.brandText, size: 28),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.offCardTitle, style: FType.bodyStrong.copyWith(color: fc.text)),
                      Text(s.offCardSub, style: FType.small.copyWith(color: fc.textSoft)),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('notif-off-close'),
                  tooltip: s.later,
                  onPressed: _close,
                  icon: Icon(Icons.close_rounded, color: fc.textSoft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
