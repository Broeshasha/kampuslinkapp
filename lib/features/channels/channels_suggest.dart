import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/tokens.dart';
import '../../ui/fhemt/channels/channel_widgets.dart' show ChannelBubble;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart' show FhemtChannel;
import '../../ui/fhemt/tokens.dart';

/// "Channels for you" in context: suggested, never automatic. Shown on at
/// most 3 days, then 2 weeks of rest; never once a channel is joined.
class ChannelsSuggestRule {
  ChannelsSuggestRule(this.prefs, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SharedPreferences prefs;
  final DateTime Function() _now;
  static const _daysKey = 'channels_suggest_days';
  static const _restKey = 'channels_suggest_rest_until';
  static const maxDays = 3;
  static const rest = Duration(days: 14);

  String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// true = show today (and counts today as one of the 3 days).
  bool showToday({required bool joinedAny}) {
    if (joinedAny) return false;
    final now = _now();
    final restUntil = DateTime.tryParse(prefs.getString(_restKey) ?? '');
    if (restUntil != null && now.isBefore(restUntil)) return false;
    final days = prefs.getStringList(_daysKey) ?? const [];
    final today = _day(now);
    if (days.contains(today)) return true;
    if (days.length >= maxDays) {
      prefs.setString(_restKey, now.add(rest).toIso8601String());
      prefs.setStringList(_daysKey, const []);
      return false;
    }
    prefs.setStringList(_daysKey, [...days, today]);
    return true;
  }
}

/// Home, once the student joined channels (onboarding or the list): one
/// small row of their channels, read from the phone (shows offline and on
/// the very first Home, at every unlock stage). Tap = the channel's feed.
class MyChannelsRow extends StatelessWidget {
  const MyChannelsRow({
    super.key,
    required this.channels,
    required this.onOpen,
    required this.onAll,
  });

  final List<FhemtChannel> channels;
  final ValueChanged<FhemtChannel> onOpen;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.myChannels,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                ),
                TextButton(onPressed: onAll, child: Text(s.allChannels)),
              ],
            ),
          ),
          SizedBox(
            height: 92 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.3),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
              itemCount: channels.length,
              separatorBuilder: (_, _) => const SizedBox(width: KSpace.sm),
              itemBuilder: (_, i) => ChannelBubble(
                channel: channels[i],
                onTap: () => onOpen(channels[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The quiet card under «تحدي اليوم».
class ChannelsSuggestCard extends StatelessWidget {
  const ChannelsSuggestCard({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, 0),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.card),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: Row(
              children: [
                Icon(Icons.forum_outlined, color: fc.brandText, size: 28),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.channelsForYou,
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                      Text(
                        s.joinWhy,
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
