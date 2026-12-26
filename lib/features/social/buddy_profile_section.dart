import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/social/buddy.dart';
import '../../ui/fhemt/buddy_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/tokens.dart';
import '../profile/profile_page.dart' show avatarFor;
import 'buddy_sheets.dart';
import 'buddy_widgets.dart';

/// Mon profil (switch social_buddy): my study buddies + «Ajouter un ami».
class BuddyProfileSection extends ConsumerWidget {
  const BuddyProfileSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(buddyOnProvider)) return const SizedBox.shrink();
    final d = ref.watch(buddyProvider).data;
    if (d == null) return const SizedBox.shrink();
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    return Padding(
      key: const ValueKey('me-buddies'),
      padding: const EdgeInsets.only(bottom: KSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: KSpace.xs, bottom: KSpace.sm),
            child: Row(
              children: [
                Expanded(child: Text(s.titlePlural, style: FType.headline.copyWith(color: fc.text))),
                Text(s.max3, style: FType.label.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
          Material(
            color: fc.surface,
            borderRadius: BorderRadius.circular(KRadius.card),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final b in d.buddies)
                  ListTile(
                    key: ValueKey('me-buddy-${b.pair}'),
                    leading: FhemtAvatar(id: avatarFor(b.nickname), size: 42),
                    title: Text(
                      BuddyStrings.nick(b.nickname),
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                    subtitle: Text(
                      b.startsTomorrow ? s.startsTomorrow : s.studiedStatus(b.studied),
                      style: FType.label.copyWith(color: b.studied ? fc.success : fc.textSoft),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 20,
                          color: buddyFlameColor(fc, b.flame),
                        ),
                        Text('${b.flame}', style: FType.number(16, color: fc.text)),
                      ],
                    ),
                    onTap: () => context.push('/buddies?p=${b.pair}'),
                  ),
                if (!d.full)
                  ListTile(
                    key: const ValueKey('me-buddy-add'),
                    leading: CircleAvatar(
                      radius: 21,
                      backgroundColor: fc.tint(fc.brand, 0.14),
                      child: Icon(Icons.add_rounded, color: fc.brandText),
                    ),
                    title: Text(s.addFriend, style: FType.bodyStrong.copyWith(color: fc.brandText)),
                    onTap: () => showBuddyInvite(context),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
