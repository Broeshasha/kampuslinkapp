import 'package:flutter/material.dart';

import '../empty_state.dart';
import '../../../core/theme/tokens.dart';
import '../fhemt_strings.dart';
import '../models.dart';
import '../skeleton.dart';
import '../tokens.dart';
import 'channel_widgets.dart';
import 'post_cards.dart';

/// Screen states shared by the channel screens.
enum FLoad { loading, ready, offline, error }

/// "My channels" + "Channels for you".
class ChannelListView extends StatefulWidget {
  const ChannelListView({
    super.key,
    required this.channels,
    required this.now,
    this.load = FLoad.ready,
    this.onOpen,
    this.onJoin,
    this.onPush,
    this.onRetry,
  });

  final List<FhemtChannel> channels;
  final DateTime now;
  final FLoad load;
  final ValueChanged<FhemtChannel>? onOpen;
  final ValueChanged<FhemtChannel>? onJoin;

  /// The bell offered right after joining (off by default).
  final void Function(FhemtChannel channel, bool on)? onPush;
  final VoidCallback? onRetry;

  @override
  State<ChannelListView> createState() => _ChannelListViewState();
}

class _ChannelListViewState extends State<ChannelListView> {
  late List<FhemtChannel> _list = widget.channels;
  final Set<String> _notifyAsked = {};

  @override
  void didUpdateWidget(ChannelListView old) {
    super.didUpdateWidget(old);
    if (old.channels != widget.channels) _list = widget.channels;
  }

  void _join(FhemtChannel c) => setState(() {
    _list = [
      for (final x in _list) x.id == c.id ? x.copyWith(joined: true) : x,
    ];
    _notifyAsked.add(c.id);
    widget.onJoin?.call(c);
  });

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    if (widget.load == FLoad.loading) {
      return SkeletonShimmer(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < 5; i++)
              const Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: KSpace.lg,
                  vertical: KSpace.md,
                ),
                child: Row(
                  children: [
                    SkeletonBlock(width: 48, height: 48, radius: 24),
                    SizedBox(width: KSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBlock(width: 140, height: 14),
                          SizedBox(height: KSpace.sm),
                          SkeletonBlock(height: 12),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    final mine = _list.where((c) => c.joined).toList();
    final suggested = _list.where((c) => !c.joined).toList();
    Widget header(String t) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        KSpace.lg,
        KSpace.lg,
        KSpace.lg,
        KSpace.xs,
      ),
      child: Text(t, style: FType.headline.copyWith(color: fc.text)),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        if (widget.load == FLoad.offline)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: Center(
              child: StateNote(
                kind: StateNoteKind.offline,
                text: s.offlineCached,
              ),
            ),
          ),
        if (widget.load == FLoad.error)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: Center(
              child: StateNote(
                kind: StateNoteKind.error,
                text: s.couldntRefresh,
                onRetry: widget.onRetry ?? () {},
              ),
            ),
          ),
        header(s.myChannels),
        if (mine.isEmpty)
          FhemtEmptyState(
            art: EmptyArt.channels,
            title: s.emptyChannels,
            compact: true,
          )
        else
          _Group(
            children: [
              for (final c in mine) ...[
                ChannelTile(
                  channel: c,
                  now: widget.now,
                  inset: KSpace.md,
                  onTap: () => widget.onOpen?.call(c),
                ),
                if (_notifyAsked.contains(c.id))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 76,
                      end: KSpace.md,
                    ),
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      // Joining never turns pushes on: off by default.
                      value: c.push,
                      onChanged: (v) => setState(() {
                        _list = [
                          for (final x in _list)
                            x.id == c.id ? x.copyWith(push: v) : x,
                        ];
                        widget.onPush?.call(c, v);
                      }),
                      title: Text(
                        s.notifySession,
                        style: FType.small.copyWith(color: fc.text),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        if (suggested.isNotEmpty) ...[
          header(s.channelsForYou),
          _Group(
            children: [
              for (final c in suggested)
                ChannelTile(
                  channel: c,
                  now: widget.now,
                  inset: KSpace.md,
                  onTap: () => widget.onOpen?.call(c),
                  onJoin: widget.load == FLoad.offline ? null : () => _join(c),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A section of the channel list: one surface card (Fhemt look, like the
/// Settings groups), rows split by a hairline.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0 && children[i] is ChannelTile)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 76,
                  color: fc.hairline,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One channel's feed. No text box: reactions + preset replies only.
class ChannelFeedView extends StatelessWidget {
  const ChannelFeedView({
    super.key,
    required this.channel,
    required this.posts,
    required this.now,
    this.load = FLoad.ready,
    this.onBack,
    this.onBell,
    this.onLeave,
    this.onRetry,
    this.onReact,
    this.onReply,
    this.onAnswer,
    this.onReport,
    this.onOpenLesson,
  });

  final FhemtChannel channel;
  final List<ChannelPost> posts;
  final DateTime now;
  final FLoad load;
  final VoidCallback? onBack;

  /// The channel's bell (pushes on / off), leave = one tap.
  final ValueChanged<bool>? onBell;
  final VoidCallback? onLeave;
  final VoidCallback? onRetry;
  final void Function(ChannelPost post, String? emoji)? onReact;
  final void Function(ChannelPost post, String key)? onReply;
  final void Function(ChannelPost post, int choice)? onAnswer;
  final ValueChanged<ChannelPost>? onReport;
  final ValueChanged<ChannelPost>? onOpenLesson;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final c = channel.subject == FSubject.general
        ? fc.brand
        : fc.subject(channel.subject);
    // "Physics · Experimental sciences": the subject is the title, the
    // rest goes on the small line (a 3-line title before).
    final cut = channel.name.indexOf(' · ');
    final title = cut < 0 ? channel.name : channel.name.substring(0, cut);
    final more = cut < 0 ? '' : channel.name.substring(cut + 3);
    final sorted = [...posts]..sort((a, b) => a.at.compareTo(b.at));
    final children = <Widget>[];
    DateTime? lastDay;
    for (final p in sorted) {
      final day = DateTime(p.at.year, p.at.month, p.at.day);
      if (lastDay != day) {
        lastDay = day;
        final today = DateTime(now.year, now.month, now.day);
        final label = day == today
            ? s.today
            : today.difference(day).inDays == 1
            ? s.yesterday
            : '${day.day}/${day.month}';
        children.add(
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: KSpace.sm),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: fc.surfaceRaised,
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                label,
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
            ),
          ),
        );
      }
      children.add(
        ChannelPostView(
          key: ValueKey(p.id),
          post: p,
          subject: channel.subject,
          now: now,
          onReact: onReact == null ? null : (e) => onReact!(p, e),
          onReply: onReply == null ? null : (k) => onReply!(p, k),
          onAnswer: onAnswer == null ? null : (c) => onAnswer!(p, c),
          onReport: onReport == null ? null : () => onReport!(p),
          onOpenLesson: onOpenLesson == null ? null : () => onOpenLesson!(p),
        ),
      );
    }
    return Column(
      children: [
        // Fhemt inner-page header (6 Dec): page colour, the title in the
        // app's one inner-page style (20 bold, one line), the subject colour
        // on the avatar and a thin line under the bar.
        Container(
          padding: EdgeInsetsDirectional.fromSTEB(
            KSpace.xs,
            MediaQuery.paddingOf(context).top + KSpace.xs,
            KSpace.xs,
            KSpace.sm,
          ),
          decoration: BoxDecoration(
            color: fc.bg,
            border: Border(
              bottom: BorderSide(color: fc.tint(c, 0.5), width: 2),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: onBack,
                icon: const BackButtonIcon(),
              ),
              ChannelAvatar(subject: channel.subject, size: 40),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FType.title.copyWith(
                        fontSize: 20,
                        height: 28 / 20,
                        color: fc.text,
                      ),
                    ),
                    Text(
                      more.isEmpty ? s.official : '$more · ${s.official}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  ],
                ),
              ),
              if (channel.joined)
                IconButton(
                  tooltip: s.notifyMe,
                  onPressed: onBell == null
                      ? null
                      : () => onBell!(!channel.push),
                  icon: Icon(
                    channel.push
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_none_rounded,
                  ),
                ),
              if (channel.joined)
                PopupMenuButton<String>(
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  onSelected: (v) {
                    if (v == 'leave') onLeave?.call();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'leave', child: Text(s.leave)),
                  ],
                ),
            ],
          ),
        ),
        if (load == FLoad.offline)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: StateNote(
              kind: StateNoteKind.offline,
              text: s.offlineCached,
            ),
          ),
        if (load == FLoad.error)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: StateNote(
              kind: StateNoteKind.error,
              text: s.couldntRefresh,
              onRetry: onRetry ?? () {},
            ),
          ),
        Expanded(
          child: load == FLoad.loading
              ? SkeletonShimmer(
                  child: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(KSpace.lg),
                    children: const [
                      SkeletonBlock(height: 180, radius: KRadius.card),
                      SizedBox(height: KSpace.md),
                      SkeletonBlock(height: 240, radius: KRadius.card),
                    ],
                  ),
                )
              : sorted.isEmpty
              ? StateNote(kind: StateNoteKind.empty, text: s.firstPostAt)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: children,
                ),
        ),
      ],
    );
  }
}

/// End of onboarding: «انضم لقنوات شعبتك». Nothing pre-ticked, Skip in
/// plain sight, no push permission here.
class JoinChannelsView extends StatefulWidget {
  const JoinChannelsView({
    super.key,
    required this.channels,
    this.offline = false,
    this.onDone,
  });

  final List<FhemtChannel> channels;
  final bool offline;

  /// The ids the student joined (empty = skipped).
  final ValueChanged<Set<String>>? onDone;

  @override
  State<JoinChannelsView> createState() => _JoinChannelsViewState();
}

class _JoinChannelsViewState extends State<JoinChannelsView> {
  final Set<String> _joined = {};

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final n = _joined.length;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => widget.onDone?.call(const {}),
              child: Text(s.skip),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.joinTitle, style: FType.title.copyWith(color: fc.text)),
                const SizedBox(height: KSpace.xs),
                Text(s.joinWhy, style: FType.body.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
          if (widget.offline)
            Padding(
              padding: const EdgeInsets.all(KSpace.xl),
              child: StateNote(kind: StateNoteKind.offline, text: s.joinLater),
            )
          else ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
                child: TextButton(
                  onPressed: () => setState(
                    () => _joined.addAll(widget.channels.map((c) => c.id)),
                  ),
                  child: Text(s.joinAll),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                itemCount: widget.channels.length,
                separatorBuilder: (_, _) => const SizedBox(height: KSpace.sm),
                itemBuilder: (context, i) {
                  final c = widget.channels[i];
                  final on = _joined.contains(c.id);
                  return Container(
                    padding: const EdgeInsets.all(KSpace.md),
                    decoration: BoxDecoration(
                      color: on ? fc.tint(c.subject.color, 0.14) : fc.surface,
                      borderRadius: BorderRadius.circular(KRadius.card),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ChannelAvatar(subject: c.subject, size: 44),
                        const SizedBox(width: KSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.name,
                                style: FType.bodyStrong.copyWith(
                                  color: fc.text,
                                ),
                              ),
                              Text(
                                c.posts,
                                style: FType.small.copyWith(color: fc.textSoft),
                              ),
                              if (c.latest.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '“${c.latest}”',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: FType.caption.copyWith(
                                      color: fc.textSoft,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: KSpace.sm),
                        on
                            ? FilledButton.tonal(
                                onPressed: () =>
                                    setState(() => _joined.remove(c.id)),
                                child: Text('✓ ${s.joined}'),
                              )
                            : OutlinedButton(
                                onPressed: () =>
                                    setState(() => _joined.add(c.id)),
                                child: Text(s.join),
                              ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
          if (widget.offline) const Spacer(),
          Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: FilledButton(
              onPressed: () => widget.onDone?.call({..._joined}),
              child: Text(n == 0 ? s.skip : s.continueN(n)),
            ),
          ),
        ],
      ),
    );
  }
}
