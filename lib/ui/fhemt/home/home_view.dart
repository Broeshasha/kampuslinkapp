import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../channels/channel_screens.dart' show FLoad;
import '../channels/channel_widgets.dart';
import '../channels/post_cards.dart';
import '../fhemt_strings.dart';
import '../look.dart';
import '../models.dart';
import '../skeleton.dart';
import '../streak.dart';
import '../tokens.dart';
import '../core/core_loop.dart';
import 'spotlight.dart';

/// The new Home: top bar + shelves from home.json (DESIGN_SPEC 6.1).
class FhemtHomeView extends StatelessWidget {
  const FhemtHomeView({
    super.key,
    required this.feed,
    required this.now,
    this.load = FLoad.ready,
    this.savedAt,
    this.streak = 0,
    this.streakToday = 0,
    this.streakDone = false,
    this.onStreakTap,
    this.controller,
    this.newStudent = false,
    this.actedOn = const {},
    this.daily5 = Daily5State.ready,
    this.daily5Done = 0,
    this.onDaily5,
    this.showDaily5 = true,
    this.onSpotAction,
    this.onRetry,
    this.onChannels,
    this.afterDaily5,
    this.maxSlides = 5,
    this.gameSlides = const [],
    this.spotExtra,
    this.daily5ReminderTime,
    this.onDaily5Reminder,
  });

  /// A slide's small second action (Night Battle «Remind me»), or null.
  final Widget? Function(SpotSlide slide)? spotExtra;

  /// «تحدي اليوم» card: the study reminder time ("18:30", null = off) and
  /// the action that opens the reminder-time choice (null = hidden).
  final String? daily5ReminderTime;
  final VoidCallback? onDaily5Reminder;

  /// Game slides made by the app (play the bot, new world, Night Battle,
  /// challenge a friend), ordered with the server's by the same rules.
  final List<SpotSlide> gameSlides;

  /// Unlock stage 1: a short Home (2 slides).
  final int maxSlides;

  final VoidCallback? onChannels;

  /// A quiet card under «تحدي اليوم» (e.g. "Channels for you"), or null.
  final Widget? afterDaily5;

  /// A spotlight slide's button (its deep link).
  final ValueChanged<SpotSlide>? onSpotAction;

  /// "Couldn't refresh" chip.
  final VoidCallback? onRetry;

  final VoidCallback? onDaily5;

  /// false for students without a bac stream (no «تحدي اليوم» file).
  final bool showDaily5;

  /// «تحدي اليوم» card: the core of the app, always right under the
  /// spotlight (founder, 1 Dec).
  final Daily5State daily5;
  final int daily5Done;

  /// New student: the spotlight shows only first match + join channels.
  final bool newStudent;

  /// Spotlight slides already acted on (they disappear).
  final Set<String> actedOn;

  final HomeFeed? feed;
  final DateTime now;
  final FLoad load;

  /// When the shown home.json was saved (offline / error chip).
  final DateTime? savedAt;
  final int streak;
  final double streakToday;
  final bool streakDone;
  final VoidCallback? onStreakTap;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final shelves = feed?.shelves ?? const <HomeShelf>[];
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: _TopBar(
          streak: streak,
          progress: streakToday,
          done: streakDone,
          onStreakTap: onStreakTap,
          onChannels: onChannels,
        ),
      ),
    ];
    if (load == FLoad.offline || load == FLoad.error) {
      final when = savedAt == null ? '' : fTime(savedAt!);
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: Center(
              child: load == FLoad.offline
                  ? StateNote(
                      kind: StateNoteKind.offline,
                      text: s.offlineHomeFrom(when),
                    )
                  : StateNote(
                      kind: StateNoteKind.error,
                      text: s.couldntRefresh,
                      onRetry: onRetry ?? () {},
                    ),
            ),
          ),
        ),
      );
    }
    final spots = orderSpotlight(
      [
        for (final j in feed?.spotlight ?? const <Map<String, dynamic>>[])
          ?SpotSlide.fromJson(j),
        ...gameSlides,
      ],
      now,
      actedOn: actedOn,
      newStudent: newStudent,
      max: maxSlides,
    );
    if (spots.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: KSpace.xs, bottom: KSpace.sm),
            child: SpotlightCarousel(
              slides: spots,
              now: now,
              offline: load == FLoad.offline,
              onAction: onSpotAction,
              extraAction: spotExtra,
            ),
          ),
        ),
      );
    }
    if (showDaily5) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: Daily5Card(
              state: load == FLoad.loading && feed == null
                  ? Daily5State.loading
                  : daily5,
              done: daily5Done,
              streak: streak,
              offline: load == FLoad.offline,
              onStart: onDaily5,
              reminderTime: daily5ReminderTime,
              onReminder: onDaily5Reminder,
            ),
          ),
        ),
      );
    }
    if (afterDaily5 != null) {
      slivers.add(SliverToBoxAdapter(child: afterDaily5));
    }
    if (load == FLoad.loading && feed == null) {
      slivers.add(
        const SliverToBoxAdapter(
          child: SkeletonShimmer(
            child: Column(
              children: [ShelfSkeleton(), ShelfSkeleton(), ShelfSkeleton()],
            ),
          ),
        ),
      );
    } else if (shelves.isEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: StateNote(kind: StateNoteKind.empty, text: s.emptyHome),
        ),
      );
    } else {
      slivers.add(
        SliverList.builder(
          itemCount: shelves.length,
          itemBuilder: (context, i) => HomeShelfView(
            shelf: shelves[i],
            now: now,
            offline: load == FLoad.offline,
          ),
        ),
      );
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 110)));
    return ColoredBox(
      color: fc.bg,
      child: CustomScrollView(controller: controller, slivers: slivers),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.streak,
    required this.progress,
    required this.done,
    this.onStreakTap,
    this.onChannels,
  });

  final int streak;
  final double progress;
  final bool done;
  final VoidCallback? onStreakTap;

  /// null = channels not shown (switch p2_channels off) - the gallery keeps
  /// the icon with a no-op.
  final VoidCallback? onChannels;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        KSpace.lg,
        MediaQuery.paddingOf(context).top + KSpace.sm,
        KSpace.sm,
        KSpace.sm,
      ),
      child: Row(
        children: [
          Text(
            'فهمت',
            style: FType.title.copyWith(color: fc.text, letterSpacing: 0),
          ),
          const SizedBox(width: 6),
          Text('Fhemt', style: FType.label.copyWith(color: fc.textSoft)),
          const Spacer(),
          StreakFlame(
            streak: streak,
            todayDone: done,
            todayProgress: progress,
            onTap: onStreakTap,
          ),
          if (onChannels != null)
            IconButton(
              tooltip: FhemtStrings.of(context).myChannels,
              onPressed: onChannels,
              icon: Icon(Icons.forum_outlined, color: fc.text),
            ),
        ],
      ),
    );
  }
}

/// One shelf; unknown data = nothing drawn.
class HomeShelfView extends StatelessWidget {
  const HomeShelfView({
    super.key,
    required this.shelf,
    required this.now,
    this.offline = false,
  });

  final HomeShelf shelf;
  final DateTime now;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final title = pickText(shelf.raw['title'], s.lang);
    Widget titled(String fallback, Widget child, {Widget? trailing}) => _Shelf(
      title: title.isEmpty ? fallback : title,
      trailing: trailing,
      child: child,
    );
    switch (shelf.type) {
      case 'banner':
        return _Banner(data: shelf.data);
      case 'mine':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeMine,
          _HRow(
            height: 150,
            children: [for (final it in shelf.items) _MineCard(item: it)],
          ),
        );
      case 'live':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeLive,
          Column(
            children: [
              for (final it in shelf.items)
                _EventCard(item: it, now: now, offline: offline, live: true),
            ],
          ),
        );
      case 'schedule':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeSchedule,
          Column(
            children: [
              for (final it in shelf.items)
                _EventCard(item: it, now: now, offline: offline, live: false),
            ],
          ),
        );
      case 'groups':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeGroups,
          _HRow(
            height: 196,
            children: [for (final it in shelf.items) _GroupCard(item: it)],
          ),
        );
      case 'challenges':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeChallenges,
          _HRow(
            height: 196,
            children: [for (final it in shelf.items) _ChallengeCard(item: it)],
          ),
        );
      case 'open_quiz':
        if (shelf.items.isEmpty) return const SizedBox.shrink();
        return titled(
          s.homeOpenQuiz,
          Column(children: [for (final it in shelf.items) _DuelCard(item: it)]),
        );
      case 'dream':
        return titled(s.homeDream, _DreamChips(items: shelf.items));
      case 'mocks':
        return titled(s.homeMocks, _MockCard(data: shelf.data));
      case 'question':
        final item = asMap(shelf.raw['item']);
        if (item.isEmpty) return const SizedBox.shrink();
        final subject = FSubject.parse(item['subject']);
        return titled(
          s.homeQotd,
          Container(
            margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            padding: const EdgeInsets.all(KSpace.lg),
            decoration: BoxDecoration(
              color: context.fc.surface,
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: PollPostCard(data: item, accent: context.fc.subject(subject)),
          ),
        );
      case 'channels':
        return _ChannelsRow(shelf: shelf);
    }
    return const SizedBox.shrink();
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              KSpace.lg,
              0,
              KSpace.sm,
              KSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: FType.headline.copyWith(color: fc.text),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Horizontal row, lazily built.
class _HRow extends StatelessWidget {
  const _HRow({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.35),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: KSpace.md),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.width = 240, this.accent});

  final Widget child;
  final double width;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: accent == null ? fc.surface : fc.tint(accent!, 0.14),
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {},
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final days = realCount(data['days_left']);
    final line = pickText(data['milestone'], s.lang);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KRadius.card),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [fc.tint(fc.brand, 0.55), fc.tint(fc.night, 0.35)],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.bacClass,
                  style: FType.headline.copyWith(color: fc.text),
                ),
                if (line.isNotEmpty)
                  Text(line, style: FType.small.copyWith(color: fc.text)),
              ],
            ),
          ),
          if (days != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Column(
                children: [
                  Text(fNum(days), style: FType.number(30, color: fc.text)),
                  Text(
                    s.bacDaysLeftLabel,
                    textAlign: TextAlign.center,
                    style: FType.caption.copyWith(color: fc.text),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MineCard extends StatelessWidget {
  const _MineCard({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final kind = item['kind'];
    final subject = item['module_id'] is int
        ? subjectForModule(item['module_id'] as int)
        : FSubject.parse(item['subject']);
    final accent = fc.chapter(
      subject,
      (item['chapter'] as int?) ?? 0,
      cdnAccent: item['accent'] as String?,
    );
    final title = pickText(item['title'], s.lang);
    final progress = (item['progress'] as num?)?.toDouble() ?? 0;
    switch (kind) {
      case 'continue':
        return _Card(
          accent: accent,
          child: Row(
            children: [
              ChapterCover(
                accent: accent,
                number: (item['chapter'] as int?) ?? 1,
                progress: progress,
                mastered: progress >= 0.8 && item['mastered'] == true,
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      s.continueChapter,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: FType.bodyStrong.copyWith(color: fc.text),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      case 'group':
        final done = realCount(item['done']);
        final goal = realCount(item['goal']);
        return _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: FType.bodyStrong.copyWith(color: fc.text)),
              if (done != null && goal != null && goal > 0) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(FRadius.pill),
                  child: LinearProgressIndicator(
                    value: (done / goal).clamp(0, 1),
                    minHeight: 8,
                    backgroundColor: fc.surfaceSunken,
                    color: fc.brand,
                  ),
                ),
                Text(
                  '${fNum(done)}/${fNum(goal)}',
                  style: FType.number(13, color: fc.textSoft),
                ),
              ],
            ],
          ),
        );
      case 'challenge':
        final day = realCount(item['day']);
        final of = realCount(item['of']);
        return _Card(
          accent: fc.flame,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(Icons.flag_rounded, color: fc.readable(fc.flame)),
              Text(
                title,
                maxLines: 2,
                style: FType.bodyStrong.copyWith(color: fc.text),
              ),
              if (day != null && of != null)
                Text('$day/$of', style: FType.number(13, color: fc.textSoft)),
            ],
          ),
        );
    }
    return const SizedBox.shrink();
  }
}

/// Live game or revision room. Count only when the server sent it. Bots and
/// replays labelled.
class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.item,
    required this.now,
    required this.offline,
    required this.live,
  });

  final Map<String, dynamic> item;
  final DateTime now;
  final bool offline, live;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final subject = FSubject.parse(item['subject']);
    final start = parseTime(item['starts_at']);
    final end = parseTime(item['ends_at']);
    final replay = item['replay'] == true;
    // A replay is played later on demand: it never looks live.
    final running =
        !replay &&
        start != null &&
        !now.isBefore(start) &&
        (end == null || now.isBefore(end));
    final soon =
        start != null &&
        start.isAfter(now) &&
        start.difference(now).inMinutes <= 20;
    final featured = live && (running || soon);
    final registered = realCount(item['players_registered']);
    final studying = realCount(item['studying_now']);
    final accent = live && item['night'] == true ? fc.night : fc.subject(subject);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
      padding: EdgeInsets.all(featured ? KSpace.lg : KSpace.md),
      decoration: BoxDecoration(
        color: featured ? fc.tint(accent, 0.24) : fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        border: running
            ? Border.all(color: fc.live.withValues(alpha: 0.7))
            : null,
        boxShadow: featured && look.glow ? FElev.glow(accent) : null,
      ),
      child: Row(
        children: [
          Container(
            width: featured ? 56 : 46,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: fc.tint(accent, 0.3),
              borderRadius: BorderRadius.circular(KRadius.chip),
            ),
            child: Column(
              children: [
                if (running)
                  Text(
                    s.liveBadge,
                    style: FType.caption.copyWith(
                      color: fc.readable(fc.live),
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else
                  Text(
                    start == null ? '--:--' : fTime(start),
                    style: FType.number(13, color: fc.text),
                  ),
              ],
            ),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pickText(item['title'], s.lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (featured ? FType.headline : FType.bodyStrong)
                      .copyWith(color: fc.text),
                ),
                Wrap(
                  spacing: KSpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (replay)
                      BotLabel(text: s.replayLabel, icon: Icons.replay_rounded),
                    if (registered != null)
                      Text(
                        s.registered(registered),
                        style: FType.caption.copyWith(color: fc.textSoft),
                      ),
                    if (studying != null)
                      Text(
                        s.studyingNow(studying),
                        style: FType.caption.copyWith(color: fc.textSoft),
                      ),
                  ],
                ),
                const SizedBox(height: KSpace.xs),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: offline
                      ? Text(
                          s.needsInternet,
                          style: FType.caption.copyWith(color: fc.textSoft),
                        )
                      : replay
                      ? FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 44),
                          ),
                          onPressed: () {},
                          child: Text(s.play),
                        )
                      : running
                      ? FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: fc.live,
                            foregroundColor: FhemtColors.onColor(fc.live),
                            minimumSize: const Size(48, 44),
                          ),
                          onPressed: () {},
                          child: Text(s.joinNow),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 44),
                          ),
                          onPressed: () {},
                          child: Text(s.remindMe),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final seats = realCount(item['seats_free']);
    final size = realCount(item['size']);
    return _Card(
      width: 200,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pickText(item['name'], s.lang),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FType.bodyStrong.copyWith(color: fc.text),
          ),
          Text(
            pickText(item['when'], s.lang),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FType.caption.copyWith(color: fc.textSoft),
          ),
          const Spacer(),
          if (seats != null && size != null)
            // Empty seats shown as empty, never filled with fake members.
            Row(
              children: [
                for (var i = 0; i < size; i++)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 3),
                    child: Icon(
                      i < size - seats
                          ? Icons.person_rounded
                          : Icons.person_outline_rounded,
                      size: 16,
                      color: i < size - seats ? fc.brandText : fc.textFaint,
                    ),
                  ),
              ],
            ),
          Row(
            children: [
              if (seats != null)
                Expanded(
                  child: Text(
                    s.seatsFree(seats),
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ),
              TextButton(onPressed: () {}, child: Text(s.join)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final days = realCount(item['days']);
    return _Card(
      width: 200,
      accent: fc.flame,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.emoji_events_outlined, color: fc.readable(fc.flame)),
          const SizedBox(height: KSpace.xs),
          Text(
            pickText(item['title'], s.lang),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: FType.bodyStrong.copyWith(color: fc.text),
          ),
          const Spacer(),
          Row(
            children: [
              if (days != null)
                Expanded(
                  child: Text(
                    s.days(days),
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ),
              TextButton(onPressed: () {}, child: Text(s.imIn)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DuelCard extends StatelessWidget {
  const _DuelCard({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final subject = FSubject.parse(item['subject']);
    final bot = item['opponent'] == 'bot';
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          ChannelAvatar(subject: subject, size: 40),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pickText(item['title'], s.lang),
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
                const SizedBox(height: 2),
                if (bot)
                  BotLabel(text: '${s.botLabel} · ${s.levelMedium}')
                else
                  Text(
                    '@${item['opponent'] ?? ''}',
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
              ],
            ),
          ),
          FilledButton.tonal(onPressed: () {}, child: Text(s.play)),
        ],
      ),
    );
  }
}

class _DreamChips extends StatelessWidget {
  const _DreamChips({required this.items});
  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Wrap(
        spacing: KSpace.sm,
        runSpacing: KSpace.sm,
        children: [
          for (final it in items)
            ActionChip(
              label: Text(pickText(it['name'], s.lang)),
              onPressed: () {},
            ),
        ],
      ),
    );
  }
}

class _MockCard extends StatelessWidget {
  const _MockCard({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          Icon(Icons.assignment_outlined, color: fc.brandText, size: 32),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Text(
              pickText(data['title'], s.lang),
              style: FType.bodyStrong.copyWith(color: fc.text),
            ),
          ),
          FilledButton(onPressed: () {}, child: Text(s.start)),
        ],
      ),
    );
  }
}

/// "My channels / Channels for you".
class _ChannelsRow extends StatelessWidget {
  const _ChannelsRow({required this.shelf});
  final HomeShelf shelf;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final mine = [
      for (final m in asMaps(shelf.raw['mine']))
        FhemtChannel.fromJson({...m, 'joined': true}, s.lang),
    ];
    final suggested = [
      for (final m in asMaps(shelf.raw['suggested']))
        FhemtChannel.fromJson({...m, 'joined': false}, s.lang),
    ];
    if (mine.isEmpty && suggested.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mine.isNotEmpty)
          _Shelf(
            title: s.myChannels,
            trailing: TextButton(onPressed: () {}, child: Text(s.allChannels)),
            child: SizedBox(
              height:
                  96 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.3),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                itemCount: mine.length,
                separatorBuilder: (_, _) => const SizedBox(width: KSpace.sm),
                itemBuilder: (_, i) => ChannelBubble(channel: mine[i]),
              ),
            ),
          ),
        if (suggested.isNotEmpty)
          _Shelf(
            title: s.channelsForYou,
            child: SizedBox(
              height:
                  160 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.3),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                itemCount: suggested.length,
                separatorBuilder: (_, _) => const SizedBox(width: KSpace.md),
                itemBuilder: (_, i) =>
                    ChannelBubble(channel: suggested[i], onJoin: () {}),
              ),
            ),
          ),
        if (mine.isEmpty && suggested.isEmpty)
          Text(
            s.emptyChannels,
            style: FType.small.copyWith(color: fc.textSoft),
          ),
      ],
    );
  }
}
