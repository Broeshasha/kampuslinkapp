import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../data/core_loop/core_loop_repository.dart';
import '../../data/core_loop/daily5_progress.dart';
import '../../data/core_loop/streak_info.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/home/home_view.dart';
import '../../ui/fhemt/streak.dart';
import 'fhemt_frame.dart';

/// Week strip labels, Monday first (the server's week: freezes, surprise).
List<String> weekLabelsMonFirst(String lang) => switch (lang) {
  'ar' => const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'],
  'fr' => const ['L', 'M', 'M', 'J', 'V', 'S', 'D'],
  _ => const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'],
};

/// The new Home (switch p2_home_v2) on real data: streak flame + sheet from
/// get_streak, «تحدي اليوم» card from today's file and this phone's progress.
/// Spotlight and shelves come with home.json (job 4): until then they are
/// simply not shown (no sample content).
class FhemtHomePage extends ConsumerStatefulWidget {
  const FhemtHomePage({super.key});

  @override
  ConsumerState<FhemtHomePage> createState() => _FhemtHomePageState();
}

class _FhemtHomePageState extends ConsumerState<FhemtHomePage> {
  bool _celebrating = false;

  @override
  void initState() {
    super.initState();
    final stream = ref.read(bacStreamProvider);
    if (stream != null) {
      // tomorrow's set ready offline (a few KB a day)
      unawaited(
        ref.read(coreLoopRepositoryProvider).prefetchDaily5Ahead(stream),
      );
    }
  }

  void _openSheet(StreakInfo info) {
    final s = FhemtStrings.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FhemtFrame(
        child: SingleChildScrollView(
          child: StreakSheetPreview(
            streak: info.current,
            answersToday: info.answersToday,
            freezes: info.freezes,
            week: info.week.length == 7
                ? info.week
                : List.filled(7, StreakDay.empty),
            weekLabels: weekLabelsMonFirst(s.lang),
          ),
        ),
      ),
    );
  }

  /// A milestone reached and not yet celebrated (on any phone): show it
  /// once, then tell the server.
  void _maybeCelebrate(StreakInfo? info) {
    final m = info?.toCelebrate;
    if (_celebrating || m == null || m.isEmpty) return;
    _celebrating = true;
    final milestone = m.last;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => FhemtFrame(
          child: Dialog(
            child: MilestoneCelebration(
              milestone: milestone,
              onContinue: () => Navigator.of(dialog).pop(),
            ),
          ),
        ),
      );
      Analytics.log('milestone_celebrated', {'days': milestone});
      for (final x in m) {
        await ref.read(streakProvider.notifier).celebrated(x);
      }
      _celebrating = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(streakProvider).value;
    final progress = ref.watch(daily5ProgressProvider);
    final isBac = ref.watch(bacStreamProvider) != null;
    _maybeCelebrate(info);
    final Daily5State daily5 = progress.done || (info?.daily5Today ?? false)
        ? Daily5State.done
        : progress.answers.isNotEmpty
        ? Daily5State.inProgress
        : Daily5State.ready;
    return FhemtFrame(
      child: Scaffold(
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => ref.read(streakProvider.notifier).refresh(),
            child: FhemtHomeView(
              feed: null,
              now: DateTime.now(),
              streak: info?.current ?? 0,
              streakToday: info?.todayProgress ?? 0,
              streakDone: info?.todayDone ?? false,
              onStreakTap: info == null ? null : () => _openSheet(info),
              showDaily5: isBac,
              daily5: daily5,
              daily5Done: progress.done
                  ? 5
                  : progress.answers.length.clamp(0, 5),
              onDaily5: isBac ? () => context.push('/daily5') : null,
            ),
          ),
        ),
      ),
    );
  }
}
