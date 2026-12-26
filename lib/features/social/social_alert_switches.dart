import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/phase2_flags.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/buddy.dart' show buddyOnProvider;
import '../../data/social/social_prefs.dart';
import '../../ui/fhemt/buddy_strings.dart';

/// The switches of the social alerts that can happen now (their feature is
/// on for this student). None on = the screen looks as before.
final socialAlertKeysProvider = Provider<List<String>>((ref) {
  final f = ref.watch(phase2FlagsProvider);
  return [
    if (ref.watch(buddyOnProvider)) ...['buddy_nudge', 'buddy_reminder'],
    if (f.socialDesk) 'desk_reactions',
    if (f.socialNotes && f.socialNotesPublic) 'note_reactions',
    if (f.socialFollow) 'new_followers',
  ];
});

/// Notifications screen, under the 5 old switches.
class SocialAlertSwitches extends ConsumerStatefulWidget {
  const SocialAlertSwitches({super.key});

  @override
  ConsumerState<SocialAlertSwitches> createState() => _SocialAlertSwitchesState();
}

class _SocialAlertSwitchesState extends ConsumerState<SocialAlertSwitches> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted && ref.read(socialAlertKeysProvider).isNotEmpty) {
        unawaited(ref.read(socialPrefsProvider.notifier).refresh());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final keys = ref.watch(socialAlertKeysProvider);
    if (keys.isEmpty) return const SizedBox.shrink();
    final s = BuddyStrings.of(context);
    final p = ref.watch(socialPrefsProvider);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
          child: Text(s.alertsGroup, style: text.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
          child: Text(s.alertsNote, style: text.bodySmall),
        ),
        for (final k in keys)
          SwitchListTile(
            key: ValueKey('social-switch-$k'),
            title: Text(s.alert(k).$1),
            subtitle: Text(s.alert(k).$2),
            value: p.get(k),
            onChanged: (v) => ref.read(socialPrefsProvider.notifier).set({k: v}),
          ),
      ],
    );
  }
}
