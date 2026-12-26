import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/auth_repository.dart';
import '../core/config/phase2_flags.dart';
import '../data/brain/brain_providers.dart' show brainRunnerProvider;
import '../data/channels/channel_reads.dart';
import '../data/channels/channels_repository.dart';
import '../core/connectivity/connectivity.dart';
import '../core/connectivity/net_health.dart';
import '../core/device/device_class.dart';
import '../core/supabase/supabase_bootstrap.dart';
import '../data/learning/feed_queue_provider.dart';
import '../core/l10n/locale_controller.dart';
import '../data/profile/waitlist_check.dart';
import '../data/providers.dart' show kampusApiProvider;
import '../data/push/push_registration.dart';
import '../data/reminders/exact_reminders.dart';
import '../data/reminders/reminder_controller.dart';
import '../data/sync/sync_controller.dart';
import '../data/notif_v2/notif_channels.dart';
import '../data/notif_v2/notif_prefs.dart';
import '../data/notif_v2/notif_push.dart' show notifEventsProvider;
import 'router.dart';

/// MASTER_PLAN 7.4: sync at start, on resume, when the network comes back,
/// right after sign-in, when Supabase is ready (it starts in the
/// background) and every 15 minutes while the app is open. Going to the
/// background saves the next Home posts for an instant next start and
/// re-plans the study reminders.
class SyncTriggers extends ConsumerStatefulWidget {
  const SyncTriggers({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SyncTriggers> createState() => _SyncTriggersState();
}

class _SyncTriggersState extends ConsumerState<SyncTriggers>
    with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _reminders;
  Timer? _firstSync;
  final _rnd = math.Random();

  /// B04: every 13-17 minutes (phones never call all at the same minute).
  void _scheduleTick() {
    _timer?.cancel();
    final wait = Duration(seconds: 13 * 60 + _rnd.nextInt(4 * 60 + 1));
    _timer = Timer(wait, () {
      _sync();
      if (mounted) _scheduleTick();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // weak phone: let Home finish drawing (cached data) before the
      // first sync starts decoding server answers on the same thread
      if (ref.read(deviceLowEndProvider)) {
        _firstSync = Timer(const Duration(seconds: 2), _sync);
      } else {
        _sync();
      }
      // Reminders start a moment after the first frame (never before Home).
      _reminders = Timer(const Duration(seconds: 1), _startReminders);
    });
  }

  void _startReminders() {
    if (!mounted || !ref.read(isSignedInProvider)) {
      return;
    }
    if (ref.read(notifV2Provider)) {
      // Notifications V2: nothing is planned on the phone; the server sends
      unawaited(ref.read(pushTokenSyncProvider)());
      unawaited(ref.read(notifPrefsProvider.notifier).refresh());
      unawaited(ref.read(notifEventsProvider).flush());
      return;
    }
    // both read now: the .then may run after this widget is gone
    final reminders = ref.read(reminderControllerProvider.notifier);
    final exact = ref.read(exactRemindersProvider.notifier);
    unawaited(reminders.start().then((_) => exact.start()));
    unawaited(ref.read(pushTokenSyncProvider)());
    unawaited(syncWaitlistCheck(ref.read(sharedPrefsProvider)));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _reminders?.cancel();
    _firstSync?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // "connected but no data": ask our servers again (the bundle may be topped up)
      unawaited(NetHealth.instance.recheck());
      _sync();
      if (mounted && ref.read(isSignedInProvider) && ref.read(notifV2Provider)) {
        // the student may have changed the permission / a channel in the
        // phone settings: sent again only when something changed
        unawaited(ref.read(pushTokenSyncProvider)());
      } else if (mounted && ref.read(isSignedInProvider)) {
        unawaited(ref.read(reminderControllerProvider.notifier).appOpened());
        // the student may have changed "Alarms & reminders" in the phone settings: re-check and replan
        unawaited(ref.read(exactRemindersProvider.notifier).recheckExact());
      }
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _saveFeed();
      // answers and minutes of this session, once ("hidden" comes first and
      // the study screens save their last minutes there)
      if (state == AppLifecycleState.paused && mounted) {
        unawaited(ref.read(syncControllerProvider.notifier).flushOnPause());
      }
      // Brain V1: events + backup go out now (nothing while it is off)
      if (mounted && ref.read(isSignedInProvider)) {
        unawaited(ref.read(brainRunnerProvider).tick(background: true));
      }
      if (mounted && ref.read(phase2FlagsProvider).channels) {
        unawaited(ref.read(channelReadStoreProvider).flush(force: true));
      }
    }
  }

  void _sync() {
    if (!mounted) {
      return;
    }
    // B04: automatic pass (resume, timer, network back): a full pass at
    // most every 5 minutes; in between only unsent answers go out.
    ref.read(syncControllerProvider.notifier).syncNow(auto: true);
    // Brain V1: the once-a-day switch check; when on, upload (30 min max)
    // and backup (about twice a day). Off: no other call.
    if (ref.read(isSignedInProvider)) {
      unawaited(ref.read(brainRunnerProvider).tick());
    }
    // Notifications V2: opened / received / nb_lobby events and a switch
    // changed offline go out with the normal sync (nothing when nothing waits)
    if (ref.read(notifV2Provider) && ref.read(isSignedInProvider)) {
      unawaited(ref.read(notifEventsProvider).flush());
      unawaited(ref.read(notifPrefsProvider.notifier).flush());
    }
    // channel joins / bells and channel taps (reactions, votes, reports)
    // waiting on the phone: sent quietly (nothing when nothing waits)
    if (ref.read(phase2FlagsProvider).channels) {
      unawaited(ref.read(myChannelsProvider.notifier).flush(force: true));
      unawaited(ref.read(channelsRepositoryProvider).flush());
      // read positions (SQL 131): batched, quiet before the SQL runs
      unawaited(ref.read(channelReadStoreProvider).flush(force: true));
    }
  }

  void _saveFeed() {
    if (!mounted || !ref.read(isSignedInProvider)) {
      return;
    }
    unawaited(ref.read(feedQueueProvider.notifier).saveSnapshot());
    // Studied today -> no reminder today; new due-card count in the text.
    if (!ref.read(notifV2Provider)) {
      unawaited(ref.read(reminderControllerProvider.notifier).refreshPlan());
    }
    unawaited(ref.read(pushTokenSyncProvider)());
  }

  @override
  Widget build(BuildContext context) {
    final v2 = ref.watch(notifV2Provider);
    if (v2) {
      // language change: channel names + the token's language
      ref.listen(localeControllerProvider, (prev, next) {
        if (prev == next) return;
        unawaited(
          createNotifChannels(ref.read(notifPlatformProvider), currentNotifLang(next)),
        );
        unawaited(ref.read(pushTokenSyncProvider)());
      });
    } else {
      listenExactReminderTriggers(ref);
    }
    // D16: the push token reaches the server for the account as soon as
    // there is one (sign-in after start, a guest becoming an account, the
    // backend ready after the 1 s start on a slow phone)
    ref.listen(authControllerProvider.select((a) => a.userId), (prev, next) {
      if (next != null && prev != next) {
        unawaited(ref.read(pushTokenSyncProvider)());
      }
    });
    ref.listen(kampusApiProvider, (prev, next) {
      if (prev == null && next != null) {
        unawaited(ref.read(pushTokenSyncProvider)());
      }
    });
    ref.listen<bool>(isOnlineProvider, (previous, next) {
      if (previous == false && next) {
        _sync();
      }
    });
    ref.listen<bool>(isSignedInProvider, (previous, next) {
      if (previous != true && next) {
        // Right after sign-in: everything of the visible modules.
        ref.read(syncControllerProvider.notifier).syncNow(force: true);
        _startReminders();
      }
      if (previous == true && !next) {
        unawaited(ref.read(reminderNotifierProvider).cancelAll());
      }
    });
    ref.listen(syncControllerProvider.select((s) => s.lastSyncedAt), (
      previous,
      next,
    ) {
      if (next != null && previous != next && !ref.read(notifV2Provider)) {
        unawaited(
          ref.read(reminderControllerProvider.notifier).syncWithServer(),
        );
      }
    });
    // A tap on a study reminder (or Start): the 10-minute review session.
    ref.listen<int>(reminderLaunchProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        ref.read(routerProvider).push('/review');
      }
    });
    ref.listen(supabaseClientProvider, (previous, next) {
      if (previous == null && next != null) {
        _sync();
      }
    });
    return widget.child;
  }
}
