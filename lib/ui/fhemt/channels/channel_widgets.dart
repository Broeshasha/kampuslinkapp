import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../core/theme/tokens.dart';
import '../fhemt_strings.dart';
import '../models.dart';
import '../tokens.dart';

/// Round avatar in the subject colour; optional unread / live dot.
class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar({
    super.key,
    required this.subject,
    this.size = 48,
    this.liveNow = false,
    this.unread = false,
  });

  final FSubject subject;
  final double size;
  final bool liveNow, unread;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    // the theme's AA subject tone (the same colour as Study and Play)
    final c = subject == FSubject.general ? fc.brand : fc.subject(subject);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  c,
                  HSLColor.fromColor(c).withLightness(0.32).toColor(),
                ],
              ),
              border: unread
                  ? Border.all(color: fc.readable(c), width: 2.5)
                  : null,
            ),
            child: Icon(
              subject.icon,
              size: size * 0.48,
              color: FhemtColors.onColor(c),
            ),
          ),
          if (liveNow)
            PositionedDirectional(
              bottom: -1,
              end: -1,
              child: Container(
                width: size * 0.3,
                height: size * 0.3,
                decoration: BoxDecoration(
                  color: fc.live,
                  shape: BoxShape.circle,
                  border: Border.all(color: fc.bg, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String timeAgoLabel(FhemtStrings s, DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return fTime(at);
  if (diff == 1) return s.yesterday;
  return '${at.day}/${at.month}';
}

/// A row in the channels list (joined or suggested).
class ChannelTile extends StatelessWidget {
  const ChannelTile({
    super.key,
    required this.channel,
    required this.now,
    this.onTap,
    this.onJoin,
    this.inset = KSpace.lg,
  });

  final FhemtChannel channel;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onJoin;

  /// Side padding (smaller when the row sits inside a card).
  final double inset;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final ch = channel;
    final unread = ch.unread ?? 0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset, vertical: KSpace.md),
        child: Row(
          children: [
            ChannelAvatar(
              subject: ch.subject,
              liveNow: ch.liveNow,
              unread: ch.joined && unread > 0,
            ),
            const SizedBox(width: KSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          ch.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.verified_rounded,
                        size: 16,
                        color: fc.brandText,
                      ),
                    ],
                  ),
                  Text(
                    ch.latest,
                    maxLines: ch.joined ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: FType.small.copyWith(color: fc.textSoft),
                  ),
                ],
              ),
            ),
            const SizedBox(width: KSpace.sm),
            if (ch.joined)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (ch.latestAt != null)
                    Text(
                      timeAgoLabel(s, ch.latestAt!, now),
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  const SizedBox(height: 4),
                  if (ch.liveNow)
                    _Pill(text: s.liveNow, color: fc.live)
                  else if (unread > 0)
                    _Pill(text: fNum(unread), color: fc.brand),
                ],
              )
            else
              // small tonal Join in the channel's colour (not a main button)
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: ch.subject == FSubject.general
                      ? fc.tint(fc.brand)
                      : fc.subjectTint(ch.subject),
                  foregroundColor: ch.subject == FSubject.general
                      ? fc.brandText
                      : fc.subject(ch.subject),
                  minimumSize: const Size(48, 40),
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                  textStyle: fFont(FType.label),
                ),
                onPressed: onJoin,
                child: Text(s.join),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(FRadius.pill),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: FType.caption.copyWith(
        color: FhemtColors.onColor(color),
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Bubble for the Home "My channels / Channels for you" row.
class ChannelBubble extends StatelessWidget {
  const ChannelBubble({
    super.key,
    required this.channel,
    this.onTap,
    this.onJoin,
  });

  final FhemtChannel channel;
  final VoidCallback? onTap, onJoin;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final ch = channel;
    if (ch.joined) {
      return InkWell(
        borderRadius: BorderRadius.circular(KRadius.card),
        onTap: onTap,
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              ChannelAvatar(
                subject: ch.subject,
                size: 60,
                liveNow: ch.liveNow,
                unread: (ch.unread ?? 0) > 0,
              ),
              const SizedBox(height: KSpace.xs),
              Text(
                ch.name.split('·').first.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: FType.caption.copyWith(color: fc.text),
              ),
            ],
          ),
        ),
      );
    }
    // Suggested: latest post readable before joining.
    return InkWell(
      borderRadius: BorderRadius.circular(KRadius.card),
      onTap: onTap,
      child: Container(
        width: 220,
        padding: const EdgeInsets.all(KSpace.md),
        decoration: BoxDecoration(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.card),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ChannelAvatar(subject: ch.subject, size: 32),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  child: Text(
                    ch.name,
                    style: FType.label.copyWith(color: fc.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            Expanded(
              child: Text(
                ch.latest,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: FType.small.copyWith(color: fc.textSoft),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: onJoin,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(s.join),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 5 fixed reactions. One per student per post; counts are real
/// totals (missing = not drawn).
class ReactionBar extends StatefulWidget {
  const ReactionBar({
    super.key,
    required this.counts,
    this.mine,
    this.onChanged,
  });

  final Map<String, int> counts;
  final String? mine;
  final ValueChanged<String?>? onChanged;

  @override
  State<ReactionBar> createState() => _ReactionBarState();
}

class _ReactionBarState extends State<ReactionBar> {
  late String? _mine = widget.mine;

  int? _count(String e) {
    final base = widget.counts[e];
    if (base == null) return null;
    // The server total included the old choice; show the student's own tap
    // at once.
    final was = widget.mine == e ? 1 : 0;
    final now = _mine == e ? 1 : 0;
    return base - was + now;
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Wrap(
      spacing: KSpace.xs,
      runSpacing: KSpace.xs,
      children: [
        for (final e in reactionEmojis)
          Semantics(
            selected: _mine == e,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(FRadius.pill),
              onTap: () {
                HapticFeedback.lightImpact();
                setState(() => _mine = _mine == e ? null : e);
                widget.onChanged?.call(_mine);
              },
              // tap area 48x48 (Android rule), the pill itself stays small
              child: Container(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                // widthFactor 1: as wide as the pill (alignment alone would
                // stretch each reaction to the whole line inside the Wrap)
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: 36,
                      minWidth: 44,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: _mine == e
                          ? fc.tint(fc.brand, 0.28)
                          : fc.surfaceSunken,
                      borderRadius: BorderRadius.circular(FRadius.pill),
                      border: _mine == e ? Border.all(color: fc.brand) : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(e, style: const TextStyle(fontSize: 16)),
                        if (_count(e) case final n? when n > 0) ...[
                          const SizedBox(width: 4),
                          Text(
                            fNum(n),
                            style: FType.number(13, color: fc.textSoft),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Preset replies, shown on a post as aggregated chips (real counts, never
/// names). Students never type.
class PresetReplies extends StatefulWidget {
  const PresetReplies({super.key, required this.counts, this.onSend});

  /// key ('got_it', 'again', 'hard') -> real count.
  final Map<String, int> counts;
  final ValueChanged<String>? onSend;

  @override
  State<PresetReplies> createState() => _PresetRepliesState();
}

class _PresetRepliesState extends State<PresetReplies> {
  String? _sent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final labels = {
      'got_it': s.presetGotIt,
      'again': s.presetExplainAgain,
      'hard': s.presetHard,
    };
    return Wrap(
      spacing: KSpace.xs,
      runSpacing: KSpace.xs,
      children: [
        for (final e in labels.entries)
          ChoiceChip(
            selected: _sent == e.key,
            showCheckmark: false,
            label: Text(
              [
                e.value,
                if ((widget.counts[e.key] ?? 0) + (_sent == e.key ? 1 : 0)
                    case final n when n > 0)
                  fNum(n),
              ].join(' · '),
            ),
            labelStyle: fFont(FType.label).copyWith(color: fc.text),
            side: BorderSide.none,
            backgroundColor: fc.surfaceSunken,
            selectedColor: fc.tint(fc.brand, 0.28),
            onSelected: _sent != null
                ? null
                : (_) {
                    setState(() => _sent = e.key);
                    widget.onSend?.call(e.key);
                  },
          ),
      ],
    );
  }
}
