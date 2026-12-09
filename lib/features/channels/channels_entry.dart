import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/phase2_flags.dart';
import '../../data/channels/channels_repository.dart';
import '../../data/home/shelves/channel_unread.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'channels_pages.dart' show joinedChannels;

/// The channels entry in Study (brief B7): a header icon with the unread
/// badge, only when the student joined a channel (switch p2_channels).
/// [subject] given (a subject page): that subject's joined channel and its
/// own count; none = all channels, total count.
class ChannelsEntryButton extends ConsumerWidget {
  const ChannelsEntryButton({super.key, this.subject});

  final FSubject? subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(phase2FlagsProvider).channels) return const SizedBox.shrink();
    final s = FhemtStrings.of(context);
    final mine = ref.watch(myChannelsProvider);
    if (mine.isEmpty) return const SizedBox.shrink();
    final joined = joinedChannels(
      ref.read(channelsRepositoryProvider).savedIndex(),
      mine,
      s.lang,
    );
    final pick = subject == null
        ? joined
        : joined.where((c) => c.subject == subject).toList();
    if (pick.isEmpty) return const SizedBox.shrink();
    final unread = ref
        .watch(channelUnreadSourceProvider)
        .unread(pick.map((c) => c.id), s.lang);
    final n = unread.values.fold(0, (a, u) => a + u.count);
    final route = subject == null ? '/channels' : '/channels/${pick.first.id}';
    return IconButton(
      key: ValueKey('study-channels-${subject?.name ?? 'all'}'),
      tooltip: n > 0 ? '${s.notifChannels} · ${s.unreadN(n)}' : s.notifChannels,
      onPressed: () => context.push(route),
      icon: Badge(
        isLabelVisible: n > 0,
        label: Text(n > 99 ? '99+' : fNum(n)),
        child: const Icon(Icons.campaign_outlined),
      ),
    );
  }
}
