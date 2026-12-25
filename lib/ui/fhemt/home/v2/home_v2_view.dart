import 'package:flutter/material.dart';

import '../../../../core/theme/tokens.dart';
import '../../../confetti.dart';
import '../../../../data/home/shelves/shelf_model.dart';
import '../../channels/channel_screens.dart' show FLoad;
import '../../empty_state.dart';
import '../../fhemt_logo.dart';
import '../../fhemt_refresh.dart';
import '../../fhemt_strings.dart';
import '../../home_strings.dart';
import '../../haptics.dart';
import '../../me/me_view.dart' show FhemtAvatar;
import '../../motion.dart';
import '../../skeleton.dart';
import '../../streak.dart';
import '../../tokens.dart';
import 'home_tint.dart';
import 'shelf_views.dart';
import '../../../responsive.dart';

export '../../motion.dart' show StaggeredEntrance;

/// The new Home (brief B): a feed of shelves, already filtered and ordered
/// by a ShelfRanker. This widget only draws: top bar + chips + hero on the
/// subject tint, then the shelves. Pure (no providers): the page and the
/// golden screens give it its data.
class HomeV2View extends StatelessWidget {
  const HomeV2View({
    super.key,
    required this.shelves,
    required this.chips,
    required this.chip,
    required this.onChip,
    required this.actions,
    required this.now,
    this.tintSubject,
    this.load = FLoad.ready,
    this.savedAt,
    this.onRetry,
    this.streak = 0,
    this.streakToday = 0,
    this.streakDone = false,
    this.onStreakTap,
    this.unreadTotal = 0,
    this.onBell,
    this.avatarId,
    this.onAvatar,
    this.embeds = const {},
    this.legacy,
    this.controller,
    this.onRefresh,
    this.entrance = false,
    this.celebrate = false,
    this.onScroll,
    this.planCard,
    this.videoCard,
    this.buddyCard,
    this.deskRow,
    this.noticeCard,
    this.onFirstCard,
  });

  /// The first card was tapped (plan, else hero, else the first shelf):
  /// once per tap, before the card's own action. Only counted.
  final VoidCallback? onFirstCard;

  /// Brain V1 stage 2 (brain on only): today's plan card drawn first, in
  /// the hero's place (the server hero then stays out). null = as before.
  final Widget? planCard;

  /// Videos (phase D): one recommended video under the plan / hero card
  /// (the widget itself is empty until the catalog has videos).
  final Widget? videoCard;

  /// Study Buddy (switch social_buddy): the common flame, under the plan.
  final Widget? buddyCard;

  /// Study Desk (switch social_desk): the circles, above everything.
  final Widget? deskRow;

  /// «Turn on reminders» (empty for almost everyone).
  final Widget? noticeCard;

  /// Ranked shelves, top to bottom.
  final List<HomeShelfV2> shelves;

  /// The chips (For you, 5 min, each subject) with their labels.
  final List<(HomeChip, String)> chips;
  final HomeChip chip;
  final ValueChanged<HomeChip> onChip;
  final ShelfActions actions;
  final DateTime now;

  /// Today's main subject (hero) or the chip's: the top tint. null = brand.
  final FSubject? tintSubject;
  final FLoad load;
  final DateTime? savedAt;
  final VoidCallback? onRetry;
  final int streak;
  final double streakToday;
  final bool streakDone;
  final VoidCallback? onStreakTap;

  /// Bell badge: real unread channel posts (0 = no badge).
  final int unreadTotal;

  /// null = no bell (channels switch off).
  final VoidCallback? onBell;
  final int? avatarId;
  final VoidCallback? onAvatar;

  /// Widgets the page provides: 'nb' (tonight's card), 'league',
  /// 'spotlight'.
  final Map<String, Widget> embeds;

  /// Draws an old home.json shelf (banner, mine, live ...).
  final Widget Function(Map<String, dynamic> raw)? legacy;
  final ScrollController? controller;

  /// Pull-to-refresh with the ف mark (null = none).
  final Future<void> Function()? onRefresh;

  /// Shelves come in one after the other (first show of Home only).
  final bool entrance;

  /// Confetti over the top: today's plan just done (once a day: the page
  /// decides).
  final bool celebrate;

  /// Scroll notifications of the feed (frame-time measurement).
  final bool Function(ScrollNotification n)? onScroll;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final hero = shelves.isNotEmpty && shelves.first.kind == ShelfKind.hero
        ? shelves.first
        : null;
    final rest = hero == null ? shelves : shelves.sublist(1);
    final accent = tintSubject == null ? fc.brand : fc.subject(tintSubject!);
    final loading = load == FLoad.loading && shelves.isEmpty;

    // tablets / laptops: the feed centred at a wide max width (shelves show
    // more cards, never bigger ones; the top tint stays full width)
    final wide = sizeClassOf(context).isWide;
    final Widget topColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          streak: streak,
          progress: streakToday,
          done: streakDone,
          onStreakTap: onStreakTap,
          unread: unreadTotal,
          onBell: onBell,
          avatarId: avatarId,
          onAvatar: onAvatar,
        ),
        ?deskRow,
        if ((load == FLoad.offline || load == FLoad.error) &&
            shelves.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: Center(
              child: load == FLoad.offline
                  ? StateNote(
                      kind: StateNoteKind.offline,
                      text: s.offlineHomeFrom(
                        savedAt == null ? '' : fTime(savedAt!),
                      ),
                    )
                  : StateNote(
                      kind: StateNoteKind.error,
                      text: s.couldntRefresh,
                      onRetry: onRetry ?? () {},
                    ),
            ),
          ),
        if (chips.length > 1)
          _Chips(chips: chips, selected: chip, onChip: onChip),
        if (planCard != null)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm, bottom: KSpace.lg),
            child: FirstCardTap(onTap: onFirstCard, child: planCard!),
          )
        else if (hero != null)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm, bottom: KSpace.lg),
            // wide Home column: the card lays its art beside the text (HeroPlanCard.wideFrom)
            child: FirstCardTap(
              onTap: onFirstCard,
              child: HeroPlanCard(shelf: hero, actions: actions),
            ),
          )
        else
          const SizedBox(height: KSpace.lg),
        ?buddyCard,
        ?noticeCard,
        ?videoCard,
      ],
    );
    final top = HomeTint(
      accent: accent,
      child: wide
          ? MaxWidthBox(maxWidth: KResponsive.wide, child: topColumn)
          : topColumn,
    );

    final slivers = <Widget>[SliverToBoxAdapter(child: top)];
    if (loading) {
      slivers.add(const SliverToBoxAdapter(child: HomeSkeleton()));
    } else if (shelves.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: switch (load) {
            FLoad.offline => FhemtEmptyState(
              art: EmptyArt.offline,
              title: s.offlineTitle,
              body: s.worksOffline,
              actionLabel: onRetry == null ? null : s.retry,
              onAction: onRetry,
            ),
            FLoad.error => FhemtEmptyState(
              art: EmptyArt.error,
              title: s.couldntRefresh,
              body: s.checkConnection,
              actionLabel: s.retry,
              onAction: onRetry ?? () {},
            ),
            _ => FhemtEmptyState(art: EmptyArt.empty, title: s.emptyHome),
          },
        ),
      );
    } else {
      slivers.add(
        SliverList.builder(
          itemCount: rest.length,
          itemBuilder: (context, i) => StaggeredEntrance(
            index: i,
            play: entrance,
            child: i == 0 && planCard == null && hero == null
                ? FirstCardTap(onTap: onFirstCard, child: _shelf(context, rest[i]))
                : _shelf(context, rest[i]),
          ),
        ),
      );
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 120)));
    // tablets / laptops: the feed centred at a wide max width (shelves
    // show more cards, never bigger ones); phones: unchanged
    Widget feed = CustomScrollView(
      key: const ValueKey('home-feed'),
      controller: controller,
      slivers: wide
          ? [
              slivers.first,
              for (final s in slivers.skip(1))
                SliverMaxWidth(maxWidth: KResponsive.wide, sliver: s),
            ]
          : slivers,
    );
    if (onScroll != null) {
      feed = NotificationListener<ScrollNotification>(
        onNotification: onScroll,
        child: feed,
      );
    }
    if (onRefresh != null) {
      feed = FhemtRefresh(onRefresh: onRefresh!, child: feed);
    }
    return ColoredBox(
      color: fc.bg,
      child: celebrate
          ? Stack(
              children: [
                feed,
                const Positioned.fill(
                  child: IgnorePointer(
                    child: ConfettiBurst(
                      key: ValueKey('home-confetti'),
                      seed: 11,
                    ),
                  ),
                ),
              ],
            )
          : feed,
    );
  }

  Widget _shelf(BuildContext context, HomeShelfV2 sh) {
    Widget framed(Widget body) =>
        ShelfFrame(shelf: sh, actions: actions, child: body);
    switch (sh.kind) {
      case ShelfKind.hero:
        return Padding(
          padding: const EdgeInsets.only(top: KSpace.lg),
          child: HeroPlanCard(shelf: sh, actions: actions),
        );
      case ShelfKind.quickPicks:
        return framed(QuickPicksGrid(items: sh.items, actions: actions));
      case ShelfKind.tallCards:
        return framed(TallCardsRow(items: sh.items, actions: actions));
      case ShelfKind.progress:
        return framed(ProgressCardsRow(items: sh.items, actions: actions));
      case ShelfKind.channels:
        if (sh.items.isEmpty) {
          final w = embeds[sh.embed];
          return w == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                  child: w,
                );
        }
        return framed(
          ChannelsShelfRows(items: sh.items, actions: actions, now: now),
        );
      case ShelfKind.listRows ||
          ShelfKind.continueRow ||
          ShelfKind.readyToLearn ||
          ShelfKind.reviewSoon ||
          ShelfKind.bacPapers ||
          ShelfKind.saved ||
          ShelfKind.seasonal:
        return framed(ShelfListRows(items: sh.items, actions: actions));
      case ShelfKind.event || ShelfKind.friendsLeague:
        final w = embeds[sh.embed];
        if (w == null) return const SizedBox.shrink();
        return framed(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: w,
          ),
        );
      case ShelfKind.spotlight:
        final w = embeds['spotlight'];
        return w == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: KSpace.lg),
                child: w,
              );
      case ShelfKind.legacy:
        final raw = sh.legacy;
        return raw == null || legacy == null
            ? const SizedBox.shrink()
            : legacy!(raw);
    }
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.streak,
    required this.progress,
    required this.done,
    this.onStreakTap,
    this.unread = 0,
    this.onBell,
    this.avatarId,
    this.onAvatar,
  });

  final int streak;
  final double progress;
  final bool done;
  final VoidCallback? onStreakTap;
  final int unread;
  final VoidCallback? onBell;
  final int? avatarId;
  final VoidCallback? onAvatar;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        KSpace.lg,
        MediaQuery.paddingOf(context).top + KSpace.sm,
        KSpace.xs,
        KSpace.xs,
      ),
      child: Row(
        children: [
          const FhemtLogo(size: 32),
          const SizedBox(width: KSpace.sm),
          // the title takes all the free space, so the streak + bell sit at the end on any width
          // (Flexible + Spacer split it in two: on a laptop the bell floated in the middle)
          Expanded(
            child: Text(
              'فهمت',
              maxLines: 1,
              style: FType.title.copyWith(color: fc.text, letterSpacing: 0),
            ),
          ),
          StreakFlame(
            streak: streak,
            todayDone: done,
            todayProgress: progress,
            onTap: onStreakTap,
          ),
          if (onBell != null)
            IconButton(
              key: const ValueKey('home-bell'),
              tooltip: FhemtStrings.of(context).myChannels,
              onPressed: onBell,
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: Icon(Icons.notifications_none_rounded, color: fc.text),
              ),
            ),
          if (avatarId != null)
            IconButton(
              key: const ValueKey('home-avatar'),
              // Nav V2: the profile (no Me tab any more)
              tooltip: FhemtStrings.of(context).tabMe,
              onPressed: onAvatar,
              icon: FhemtAvatar(id: avatarId!, size: 32),
            ),
        ],
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({
    required this.chips,
    required this.selected,
    required this.onChip,
  });
  final List<(HomeChip, String)> chips;
  final HomeChip selected;
  final ValueChanged<HomeChip> onChip;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    return SizedBox(
      height: 48 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: KSpace.sm),
        itemBuilder: (context, i) {
          final (c, label) = chips[i];
          final on = c == selected;
          final color = c.subject == null ? fc.brand : fc.subject(c.subject!);
          final fill = on
              ? FhemtColors.mainFill(color)
              : fc.surface.withValues(alpha: 0.9);
          return Semantics(
            selected: on,
            button: true,
            child: InkWell(
              key: ValueKey('chip-${c.id}'),
              borderRadius: BorderRadius.circular(FRadius.pill),
              onTap: () {
                Haptics.selection();
                onChip(c);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Center(
                  child: AnimatedContainer(
                    duration: FMotion.fast,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(FRadius.pill),
                      border: Border.all(color: on ? fill : fc.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (c.subject != null) ...[
                          Icon(
                            c.subject!.icon,
                            size: 16,
                            color: on ? FhemtColors.onMain : color,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          label,
                          style: FType.label.copyWith(
                            color: on ? FhemtColors.onMain : fc.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Loading Home: the shape of the hero + a grid + a row, shimmering (no
/// spinner on Home). Still in lite / reduce motion.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const SkeletonShimmer(
    key: ValueKey('home-skeleton'),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBlock(height: 180, radius: KRadius.card),
          SizedBox(height: KSpace.lg),
          SkeletonBlock(width: 140, height: 18),
          SizedBox(height: KSpace.md),
          Row(
            children: [
              Expanded(child: SkeletonBlock(height: 96, radius: KRadius.card)),
              SizedBox(width: KSpace.md),
              Expanded(child: SkeletonBlock(height: 96, radius: KRadius.card)),
              SizedBox(width: KSpace.md),
              Expanded(child: SkeletonBlock(height: 96, radius: KRadius.card)),
            ],
          ),
          SizedBox(height: KSpace.lg),
          SkeletonBlock(width: 120, height: 18),
          SizedBox(height: KSpace.md),
          SkeletonBlock(height: 64, radius: KRadius.card),
        ],
      ),
    ),
  );
}

/// Chips of a stream: For you · 5 min · each subject (once).
List<(HomeChip, String)> homeChips(
  HomeStrings t,
  List<(FSubject, String)> subjects,
) {
  final seen = <FSubject>{};
  return [
    (HomeChip.forYou, t.chipForYou),
    (HomeChip.fiveMin, t.chipFiveMin),
    for (final (subj, name) in subjects)
      if (subj != FSubject.general && seen.add(subj))
        (HomeChip.subject(subj), name),
  ];
}

/// Sees a tap on [child] without taking it: a short press that did not
/// move (a scroll or a long press is not a tap).
class FirstCardTap extends StatefulWidget {
  const FirstCardTap({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<FirstCardTap> createState() => _FirstCardTapState();
}

class _FirstCardTapState extends State<FirstCardTap> {
  PointerDownEvent? _down;

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return Listener(
      onPointerDown: (e) => _down = e,
      onPointerCancel: (_) => _down = null,
      onPointerUp: (e) {
        final d = _down;
        _down = null;
        if (d == null || d.pointer != e.pointer) return;
        if ((e.position - d.position).distance > 18) return; // kTouchSlop
        if (e.timeStamp - d.timeStamp > const Duration(milliseconds: 500)) return;
        widget.onTap?.call();
      },
      child: widget.child,
    );
  }
}
