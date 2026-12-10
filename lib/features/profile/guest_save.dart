import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_repository.dart';
import '../../core/logging/logger.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/learning/learning_providers.dart'
    show lessonsDoneProvider, serverStatsProvider, studyDaysProvider;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'account_actions.dart';
import '../../ui/responsive.dart';

/// Guest -> Google on the same account (nothing moves). Calm messages only.
/// Returns true when the progress is now saved.
Future<bool> saveGuestWithGoogle(BuildContext context, WidgetRef ref) async {
  final s = FhemtStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  try {
    final r = await ref.read(authRepositoryProvider).linkGoogle();
    switch (r) {
      case LinkResult.linked:
        Analytics.log('guest_linked');
        say(s.progressSaved);
        return true;
      case LinkResult.googleTaken:
        Analytics.log('guest_link_taken');
        say(s.googleTaken);
        return false;
      case LinkResult.canceled:
        return false;
    }
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'guest link google');
    say(s.guestFailed);
    return false;
  }
}

/// The guest card waits for real progress (nothing to save at first launch).
bool hasProgressToSave({
  required int lessonsDone,
  required int studySeconds,
  required int xp,
  required int streak,
}) => lessonsDone > 0 || studySeconds >= 60 || xp > 0 || streak > 0;

/// Profile, guests only: «احفظ تقدّمك». No pop-up, no push: this card only.
/// From a 3-day streak it names the streak.
class GuestSaveCard extends ConsumerStatefulWidget {
  const GuestSaveCard({super.key});

  @override
  ConsumerState<GuestSaveCard> createState() => _GuestSaveCardState();
}

class _GuestSaveCardState extends ConsumerState<GuestSaveCard> {
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    await saveGuestWithGoogle(context, ref);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isGuestProvider)) return const SizedBox.shrink();
    final stats = ref.watch(serverStatsProvider).value;
    final streak = int.tryParse('${stats?['current_streak'] ?? 0}') ?? 0;
    // «later», never at first launch (founder, build 15): only once there is
    // progress worth saving (a lesson, some study time, XP or a streak).
    if (!hasProgressToSave(
      lessonsDone: ref.watch(lessonsDoneProvider).value ?? 0,
      studySeconds: (ref.watch(studyDaysProvider).value ?? const {}).values
          .fold<int>(0, (a, b) => a + b),
      xp: int.tryParse('${stats?['xp'] ?? 0}') ?? 0,
      streak: streak,
    )) {
      return const SizedBox.shrink();
    }
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    // Text first, the button under it (full width): nothing squeezed at
    // 320-360 dp or text x1.3 (the button used to sit in the same row).
    return Container(
      key: const ValueKey('guest-save-card'),
      margin: const EdgeInsets.only(bottom: KSpace.lg),
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: fc.tint(fc.brand, 0.14),
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_done_outlined, color: fc.brandText, size: 28),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.saveProgress,
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      streak >= 3
                          ? s.saveStreakLine(streak)
                          : s.saveProgressLine,
                      style: FType.small.copyWith(color: fc.textSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.md),
          FilledButton.tonal(
            onPressed: _busy ? null : _save,
            child: Text(s.linkGoogle, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}

/// Sign out. A guest first sees a calm sheet: save with Google (main) or
/// sign out anyway (second, red). Google accounts sign out as before.
Future<void> signOutWithGuestCheck(BuildContext context, WidgetRef ref) async {
  if (!ref.read(isGuestProvider)) {
    await signOutEverywhere(ref);
    return;
  }
  Analytics.log('guest_signout_warned');
  final s = FhemtStrings.of(context);
  final kc = context.kc;
  final choice = await showFSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.guestSignOutTitle,
              textAlign: TextAlign.center,
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: KSpace.sm),
            Text(s.guestSignOutBody, textAlign: TextAlign.center),
            const SizedBox(height: KSpace.lg),
            FilledButton(
              onPressed: () => Navigator.of(sheet).pop('save'),
              child: Text(s.saveWithGoogle),
            ),
            const SizedBox(height: KSpace.xs),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: kc.danger),
              onPressed: () => Navigator.of(sheet).pop('out'),
              child: Text(s.signOutAnyway),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  if (choice == 'save') {
    await saveGuestWithGoogle(context, ref);
  } else if (choice == 'out') {
    await signOutEverywhere(ref);
  }
}
