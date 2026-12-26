import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/social/desk.dart';
import '../../ui/fhemt/buddy_strings.dart' show BuddyStrings;
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../profile/profile_page.dart' show avatarFor, shownAvatarProvider;
import 'notes_widgets.dart' show showNoteLine;

/// The top of Home: «Mon bureau» first, then the desks of the last 24 hours.
/// Amber ring = new, grey = seen. Nobody posted and I cannot post = nothing.
class DeskCircles extends ConsumerStatefulWidget {
  const DeskCircles({super.key});

  @override
  ConsumerState<DeskCircles> createState() => _DeskCirclesState();
}

class _DeskCirclesState extends ConsumerState<DeskCircles> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(deskProvider.notifier).refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(ref.read(deskProvider.notifier).refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(deskProvider);
    if (d == null || (!d.canPost && d.stories.isEmpty)) return const SizedBox.shrink();
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final big = MediaQuery.textScalerOf(context).scale(12) / 12;
    void add() => context.push('/desk/new');
    return SizedBox(
      key: const ValueKey('home-desks'),
      height: 80 + 20 * big,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
        children: [
          if (d.canPost)
            _Circle(
              key: const ValueKey('desk-mine'),
              avatar: ref.watch(shownAvatarProvider),
              name: d.refused
                  ? s.notPublished
                  : d.pending > 0
                  ? s.inCheck
                  : s.myDesk,
              ring: d.mine.isEmpty ? null : fc.brandText,
              onTap: () {
                if (d.refused) {
                  showNoteLine(context, s.deskBlocked);
                  ref.read(deskProvider.notifier).refusedSeen();
                } else if (d.mine.isNotEmpty) {
                  unawaited(context.push('/desk'));
                } else if (d.pending > 0) {
                  showNoteLine(context, s.deskChecking);
                } else {
                  add();
                }
              },
              plus: d.leftToday > 0 ? add : null,
            ),
          for (final t in d.stories)
            _Circle(
              key: ValueKey('desk-${t.nickname}'),
              avatar: avatarFor(t.nickname),
              name: BuddyStrings.nick(t.nickname),
              ring: d.isSeen(t) ? fc.hairline : fc.spark,
              onTap: () => context.push('/desk?u=${Uri.encodeQueryComponent(t.nickname)}'),
            ),
        ],
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({super.key, required this.avatar, required this.name, required this.onTap, this.ring, this.plus});

  final int avatar;
  final String name;
  final Color? ring;
  final VoidCallback onTap;
  final VoidCallback? plus;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Semantics(
      button: true,
      label: name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KRadius.chip),
        child: SizedBox(
          width: 80,
          child: Column(
            children: [
              SizedBox(
                width: 62,
                height: 62,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: ring == null ? null : Border.all(color: ring!, width: 3),
                      ),
                      child: FhemtAvatar(id: avatar, size: 50),
                    ),
                    if (plus != null)
                      PositionedDirectional(
                        end: -4,
                        bottom: -4,
                        child: GestureDetector(
                          key: const ValueKey('desk-add'),
                          behavior: HitTestBehavior.opaque,
                          onTap: plus,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: CircleAvatar(
                              radius: 11,
                              backgroundColor: fc.bg,
                              child: CircleAvatar(
                                radius: 9,
                                backgroundColor: fc.brand,
                                child: const Icon(Icons.add_rounded, size: 15, color: FPalette.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FType.small.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
