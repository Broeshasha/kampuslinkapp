import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import 'profile_page.dart' show shownAvatarProvider;

/// Nav V2 (founder 16 Dec): the Me tab is gone. The profile (everything Me
/// had) opens from this round avatar at the top end of each tab, like
/// YouTube Music. The drawn avatar only, never a name.
void openProfile(BuildContext context) => GoRouter.of(context).push('/profile');

class ProfileAvatarButton extends ConsumerWidget {
  const ProfileAvatarButton({super.key, this.size = 32, this.dense = false});

  final double size;

  /// 40 dp instead of 48 (a title bar over the Reels cards).
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    key: const ValueKey('profile-avatar'),
    tooltip: FhemtStrings.of(context).tabMe,
    onPressed: () => openProfile(context),
    padding: dense ? const EdgeInsets.all(4) : null,
    constraints: dense
        ? const BoxConstraints(minWidth: 40, minHeight: 40)
        : null,
    icon: FhemtAvatar(id: ref.watch(shownAvatarProvider), size: size),
  );
}
