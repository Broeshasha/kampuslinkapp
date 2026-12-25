import 'package:flutter/material.dart';

import '../../../../core/theme/tokens.dart';
import '../../../../data/home/art_manifest.dart' show ArtManifest, ArtShape;
import '../../../../data/home/shelves/shelf_model.dart';
import '../../channels/channel_widgets.dart' show ChannelAvatar;
import '../../fhemt_strings.dart';
import '../../home_strings.dart';
import '../../tokens.dart';
import '../../motion.dart';
import 'chapter_art.dart';
import 'subject_art.dart';
import '../../../responsive.dart';

/// What a shelf can ask the page to do.
class ShelfActions {
  const ShelfActions({
    required this.onItem,
    required this.onMenu,
    required this.onRoute,
    this.onHero,
    this.onBonus,
    this.reminderTime,
    this.onReminder,
  });

  /// The study reminder time on the hero ("18:30"; null = off) and the
  /// choice of the time (kept from the old «تحدي اليوم» card).
  final String? reminderTime;
  final VoidCallback? onReminder;

  /// An item was tapped (the page opens it and records the open).
  final void Function(ShelfItem item) onItem;

  /// The item's ⋯ (bottom sheet menu).
  final void Function(ShelfItem item) onMenu;

  /// "See all" / "Play all" / a hero link: an app route.
  final void Function(String route) onRoute;

  /// The hero's big button.
  final VoidCallback? onHero;

  /// "Done for today": the bonus (1 min of cards).
  final VoidCallback? onBonus;
}

/// The default title of a shelf kind (the server may send its own).
String shelfTitle(HomeShelfV2 s, HomeStrings t) {
  if (s.title.isNotEmpty) return s.title;
  return switch (s.kind) {
    ShelfKind.hero => t.todaysPlan,
    ShelfKind.quickPicks => t.quickPicks,
    ShelfKind.tallCards => t.twoMinCards,
    ShelfKind.listRows => t.fixMistakes,
    ShelfKind.continueRow => t.continueShelf,
    ShelfKind.readyToLearn => t.readyToLearn,
    ShelfKind.reviewSoon => t.reviewSoon,
    ShelfKind.event => t.tonight,
    ShelfKind.progress => t.yourSubjects,
    ShelfKind.bacPapers => t.bacPapers,
    ShelfKind.channels => t.yourChannels,
    ShelfKind.friendsLeague => t.friendsLeague,
    ShelfKind.saved => t.saved,
    ShelfKind.seasonal => t.highlights,
    ShelfKind.spotlight || ShelfKind.legacy => '',
  };
}

/// A shelf: title row ("See all" when a list page exists, "Play all" for
/// cards / mistakes) + its body.
class ShelfFrame extends StatelessWidget {
  const ShelfFrame({
    super.key,
    required this.shelf,
    required this.child,
    required this.actions,
  });

  final HomeShelfV2 shelf;
  final Widget child;
  final ShelfActions actions;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = HomeStrings.of(context);
    final title = shelfTitle(shelf, t);
    final playAll = shelf.data['play_all'];
    return Padding(
      key: ValueKey('shelf-${shelf.id}'),
      padding: const EdgeInsets.only(top: KSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                KSpace.lg,
                0,
                KSpace.xs,
                KSpace.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (shelf.kicker.isNotEmpty)
                          Text(
                            shelf.kicker,
                            style: FType.label.copyWith(color: fc.textSoft),
                          ),
                        Text(
                          title,
                          style: FType.headline.copyWith(color: fc.text),
                        ),
                      ],
                    ),
                  ),
                  if (playAll is String && isAppRoute(playAll))
                    _TextAction(
                      key: ValueKey('play-all-${shelf.id}'),
                      icon: Icons.play_arrow_rounded,
                      label: t.playAll,
                      onTap: () => actions.onRoute(playAll),
                    ),
                  if (shelf.seeAll != null)
                    _TextAction(
                      key: ValueKey('see-all-${shelf.id}'),
                      label: t.seeAll,
                      onTap: () => actions.onRoute(shelf.seeAll!),
                    ),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.fc.brandText;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: c,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) Icon(icon, size: 20),
          Text(label, style: FType.label.copyWith(color: c)),
        ],
      ),
    );
  }
}

/// ⋯ with a 48 dp touch area (drawn small on a picture).
class MoreButton extends StatelessWidget {
  const MoreButton({super.key, required this.onTap, this.onPicture = false});
  final VoidCallback onTap;
  final bool onPicture;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Semantics(
      button: true,
      label: HomeStrings.of(context).more,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: onPicture
                ? Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: FPalette.shade.withValues(alpha: 0.38),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: FPalette.white,
                    ),
                  )
                : Icon(Icons.more_horiz_rounded, color: fc.textSoft),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ hero

/// Today's plan: title, time, step progress, one big Continue, chapter art.
/// Done: "Done for today" + the bonus (cards) and tonight's Night Battle.
class HeroPlanCard extends StatelessWidget {
  const HeroPlanCard({super.key, required this.shelf, required this.actions});

  final HomeShelfV2 shelf;
  final ShelfActions actions;

  /// From this card width on, the art sits beside the text (laptop Home).
  static const double wideFrom = 720;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = HomeStrings.of(context);
    final d = shelf.data;
    final done = d['done'] == true;
    final total = d['steps_total'] is int ? d['steps_total'] as int : 0;
    final stepsDone = d['steps_done'] is int ? d['steps_done'] as int : 0;
    final minutes = d['minutes'] is int ? d['minutes'] as int : null;
    final title = d['title'] is String ? d['title'] as String : shelf.title;
    final subject = shelf.subject;
    final accent = subject == null ? fc.brand : fc.subject(subject);
    final nbTime = d['nb_time'] is String ? d['nb_time'] as String : null;
    return Container(
      key: const ValueKey('home-hero'),
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: fc.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      // phones: art on top (as before); wide cards (laptop Home column): art beside the text, so the card
      // fills the column without stretching anything (founder 10 Dec). The text side sets the height.
      child: LayoutBuilder(
        builder: (context, box) {
          // the plan's chapter first, then the subject's other chapters,
          // slowly one after the other (founder 16 Dec); no subject = mixed
          final art = SubjectArt(
            key: const ValueKey('hero-art'),
            subject: subject,
            chapterId: d['chapter'] is String ? d['chapter'] as String : null,
            modules: subject == null && d['chapter'] is! String
                ? studentModules(context)
                : null,
            shape: ArtShape.wide,
            radius: 0,
            icon: subject == null ? Icons.bolt_rounded : null,
          );
          final content = Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.todaysPlan,
                  style: FType.label.copyWith(color: fc.readable(accent)),
                ),
                const SizedBox(height: 2),
                Text(
                  done ? t.doneToday : title,
                  style: FType.title.copyWith(color: fc.text),
                ),
                if (!done) ...[
                  const SizedBox(height: KSpace.xs),
                  Wrap(
                    spacing: KSpace.md,
                    runSpacing: 4,
                    children: [
                      if (minutes != null)
                        _Meta(
                          icon: Icons.schedule_rounded,
                          text: t.aboutMin(minutes),
                        ),
                      if (total > 0)
                        _Meta(
                          icon: Icons.flag_rounded,
                          text: t.step((stepsDone + 1).clamp(1, total), total),
                        ),
                    ],
                  ),
                  if (total > 0) ...[
                    const SizedBox(height: KSpace.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(FRadius.pill),
                      child: LinearProgressIndicator(
                        key: const ValueKey('hero-progress'),
                        value: stepsDone / total,
                        minHeight: 8,
                        backgroundColor: fc.surfaceSunken,
                        color: accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: KSpace.md),
                  Pressable(
                    enabled: actions.onHero != null,
                    child: FilledButton(
                      key: const ValueKey('hero-continue'),
                      style: FhemtColors.mainButton(
                        accent,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: actions.onHero,
                      child: Text(stepsDone > 0 ? t.continueBtn : t.start),
                    ),
                  ),
                  if (actions.onReminder != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey('hero-reminder'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: fc.textSoft,
                        ),
                        onPressed: actions.onReminder,
                        icon: Icon(
                          actions.reminderTime == null
                              ? Icons.alarm_add_rounded
                              : Icons.alarm_rounded,
                          size: 18,
                        ),
                        label: Text(
                          actions.reminderTime ??
                              FhemtStrings.of(context).remindMe,
                          style: FType.label.copyWith(color: fc.textSoft),
                        ),
                      ),
                    ),
                ] else ...[
                  const SizedBox(height: KSpace.sm),
                  if (actions.onBonus != null)
                    Pressable(
                      child: OutlinedButton.icon(
                        key: const ValueKey('hero-bonus'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: actions.onBonus,
                        icon: const Icon(Icons.style_rounded),
                        label: Text(t.bonusCards),
                      ),
                    ),
                  if (nbTime != null) ...[
                    const SizedBox(height: KSpace.xs),
                    Pressable(
                      child: OutlinedButton.icon(
                        key: const ValueKey('hero-nb'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => actions.onRoute('/nb'),
                        icon: Icon(Icons.nightlight_round, color: fc.night),
                        label: Text(t.nbAt(nbTime)),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          );
          if (box.maxWidth < HeroPlanCard.wideFrom) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(aspectRatio: 16 / 6, child: art),
                content,
              ],
            );
          }
          final artWidth = (box.maxWidth * 0.42).floorToDouble();
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 240),
            child: Stack(
              children: [
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end: 0,
                  width: artWidth,
                  child: art,
                ),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: artWidth),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: content,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: fc.textSoft),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text, style: FType.small.copyWith(color: fc.textSoft)),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- quick picks

/// 3 columns, natural height (text 1.3 never cut).
class QuickPicksGrid extends StatelessWidget {
  const QuickPicksGrid({super.key, required this.items, required this.actions});
  final List<ShelfItem> items;
  final ShelfActions actions;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = KSpace.md;
          // phones: 3 a row (as before); wider: more items, same size
          final n = sizeClassOf(context).isCompact
              ? 3
              : gridColumns(box.maxWidth, itemWidth: 120, gap: gap, min: 3);
          final w = ((box.maxWidth - (n - 1) * gap) / n).floorToDouble();
          return Wrap(
            spacing: gap,
            runSpacing: KSpace.md,
            children: [
              for (final it in items)
                SizedBox(
                  width: w,
                  child: Pressable(
                    child: InkWell(
                      key: ValueKey('item-${it.id}'),
                      borderRadius: BorderRadius.circular(KRadius.card),
                      onTap: () => actions.onItem(it),
                      onLongPress: () => actions.onMenu(it),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 1,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ItemArt(item: it, icon: it.icon),
                                PositionedDirectional(
                                  top: -6,
                                  end: -6,
                                  child: MoreButton(
                                    key: ValueKey('more-${it.id}'),
                                    onPicture: true,
                                    onTap: () => actions.onMenu(it),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            it.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: FType.label.copyWith(color: fc.text),
                          ),
                          if (it.subtitle.isNotEmpty)
                            Text(
                              it.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: FType.caption.copyWith(color: fc.textSoft),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------- tall cards row

/// 2-minute cards: tall 3:4 cards, title on a dark scrim (AA on any art).
class TallCardsRow extends StatelessWidget {
  const TallCardsRow({super.key, required this.items, required this.actions});
  final List<ShelfItem> items;
  final ShelfActions actions;

  static const width = 124.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: width * 4 / 3,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: KSpace.md),
        itemBuilder: (context, i) {
          final it = items[i];
          return SizedBox(
            width: width,
            child: Pressable(
              child: InkWell(
                key: ValueKey('item-${it.id}'),
                borderRadius: BorderRadius.circular(KRadius.card),
                onTap: () => actions.onItem(it),
                onLongPress: () => actions.onMenu(it),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(KRadius.card),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ItemArt(
                        item: it,
                        shape: ArtShape.tall,
                        radius: KRadius.card,
                        icon: it.subject == null ? Icons.style_rounded : null,
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.35, 1],
                            colors: [FPalette.clear, FPalette.scrim80],
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        start: KSpace.sm,
                        end: KSpace.sm,
                        bottom: KSpace.sm,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              it.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: FType.label.copyWith(
                                color: FPalette.white,
                              ),
                            ),
                            if (it.subtitle.isNotEmpty)
                              Text(
                                it.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: FType.caption.copyWith(
                                  color: FPalette.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                      PositionedDirectional(
                        top: -4,
                        end: -4,
                        child: MoreButton(
                          key: ValueKey('more-${it.id}'),
                          onPicture: true,
                          onTap: () => actions.onMenu(it),
                        ),
                      ),
                    ],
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

// -------------------------------------------------------------- list rows

/// Rows: picture, title, subtitle, ⋯ (mistakes, continue, ready to learn,
/// review, bac papers, saved, seasonal).
class ShelfListRows extends StatelessWidget {
  const ShelfListRows({
    super.key,
    required this.items,
    required this.actions,
    this.max = 4,
  });
  final List<ShelfItem> items;
  final ShelfActions actions;
  final int max;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final rows = [
      for (final it in items.take(max))
        InkWell(
          key: ValueKey('item-${it.id}'),
          onTap: () => actions.onItem(it),
          onLongPress: () => actions.onMenu(it),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(KSpace.lg, 6, 0, 6),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 52,
                    child: ItemArt(
                      item: it,
                      icon: it.icon ?? _kindIcon(it.kind),
                      radius: KRadius.chip,
                      small: true,
                    ),
                  ),
                  const SizedBox(width: KSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          it.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                        if (it.subtitle.isNotEmpty)
                          Text(
                            it.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FType.small.copyWith(color: fc.textSoft),
                          ),
                        if (it.progress != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(FRadius.pill),
                              child: LinearProgressIndicator(
                                value: it.progress,
                                minHeight: 4,
                                backgroundColor: fc.surfaceSunken,
                                color: it.subject == null
                                    ? fc.brand
                                    : fc.subject(it.subject!),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  MoreButton(
                    key: ValueKey('more-${it.id}'),
                    onTap: () => actions.onMenu(it),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
    // phones: one column (as before); wide windows: two columns of rows
    if (sizeClassOf(context).isCompact || rows.length < 2) {
      return Column(children: rows);
    }
    return Column(
      children: [
        for (var i = 0; i < rows.length; i += 2)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: rows[i]),
              Expanded(
                child: i + 1 < rows.length
                    ? rows[i + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
      ],
    );
  }
}

/// The student's modules (one per subject) known to the art scope, for
/// mixed tiles ("Today's cards", "Review set"); null = none known.
List<int>? studentModules(BuildContext context) {
  final m = ArtScope.of(context)?.modules.values.toSet().toList();
  return m == null || m.isEmpty ? null : m;
}

/// The module an item is about, read from its route ('/reels?module=3003',
/// 'app:map:3003') or its chapter ('3003-ch2'); null = not known.
int? itemModule(ShelfItem it) {
  final r = it.route ?? '';
  final m =
      RegExp(r'[?&]module=(\d+)').firstMatch(r) ??
      RegExp(r'^app:map:(\d+)$').firstMatch(r);
  if (m != null) return int.tryParse(m[1]!);
  return ArtManifest.moduleOf(it.chapterId);
}

/// An item's picture (founder 16 Dec: pictures instead of icon tiles):
/// - about one chapter (a level, something to continue): that chapter, still;
/// - about a subject (its worlds, its cards, the bot match): the subject's
///   chapter pictures, slowly one after the other;
/// - today's cards / the review set (all subjects): one picture per subject;
/// - nothing to show (challenge a friend, no art yet): the icon tile.
class ItemArt extends StatelessWidget {
  const ItemArt({
    super.key,
    required this.item,
    this.shape = ArtShape.square,
    this.icon,
    this.radius = 16,
    this.small = false,
  });

  final ShelfItem item;
  final ArtShape shape;
  final IconData? icon;
  final double radius;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final it = item;
    final mixed =
        it.subject == null &&
        it.chapterId == null &&
        itemModule(it) == null &&
        (it.kind == ItemKind.cards || it.kind == ItemKind.review);
    final all = mixed ? studentModules(context) : null;
    return SubjectArt(
      subject: it.subject,
      moduleId: itemModule(it),
      // the review set starts at the other end (two tiles side by side
      // never show the same picture)
      modules: it.kind == ItemKind.review ? all?.reversed.toList() : all,
      chapterId: it.chapterId,
      // no subject and not mixed (challenge, a question with no subject):
      // nothing to pick from, the icon tile stays
      shape: shape,
      icon: icon,
      radius: radius,
      small: small,
      rotate: it.chapterId == null,
    );
  }
}

IconData? _kindIcon(ItemKind k) => switch (k) {
  ItemKind.question => Icons.help_outline_rounded,
  ItemKind.cards => Icons.style_rounded,
  ItemKind.lesson => Icons.menu_book_rounded,
  ItemKind.paper => Icons.description_outlined,
  ItemKind.review => Icons.replay_rounded,
  ItemKind.bot => Icons.smart_toy_outlined,
  _ => null,
};

// --------------------------------------------------------------- channels

/// Your channels: picture, name, one-line last post, time, unread badge.
class ChannelsShelfRows extends StatelessWidget {
  const ChannelsShelfRows({
    super.key,
    required this.items,
    required this.actions,
    required this.now,
  });
  final List<ShelfItem> items;
  final ShelfActions actions;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final t = HomeStrings.of(context);
    String when(DateTime at) =>
        at.year == now.year && at.month == now.month && at.day == now.day
        ? fTime(at)
        : '${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}';
    return Column(
      children: [
        for (final it in items.take(4))
          InkWell(
            key: ValueKey('item-${it.id}'),
            onTap: () => actions.onItem(it),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.lg,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    ChannelAvatar(
                      subject: it.subject ?? FSubject.general,
                      size: 48,
                      unread: (it.unread ?? 0) > 0,
                    ),
                    const SizedBox(width: KSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FType.bodyStrong.copyWith(color: fc.text),
                          ),
                          if (it.subtitle.isNotEmpty)
                            Text(
                              it.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: FType.small.copyWith(
                                color: (it.unread ?? 0) > 0
                                    ? fc.text
                                    : fc.textSoft,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: KSpace.sm),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (it.at != null)
                          Text(
                            when(it.at!),
                            style: FType.caption.copyWith(color: fc.textSoft),
                          ),
                        if ((it.unread ?? 0) > 0)
                          Container(
                            key: ValueKey('unread-${it.id}'),
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 1,
                            ),
                            constraints: const BoxConstraints(minWidth: 22),
                            decoration: BoxDecoration(
                              color: FhemtColors.mainFill(fc.success),
                              borderRadius: BorderRadius.circular(FRadius.pill),
                            ),
                            child: Semantics(
                              label: t.unread(it.unread!),
                              child: Text(
                                it.unread! > 99 ? '99+' : '${it.unread}',
                                textAlign: TextAlign.center,
                                style: FType.label.copyWith(
                                  color: FhemtColors.onMain,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// --------------------------------------------------------------- progress

/// Your subjects: one small card per subject with its real readiness.
class ProgressCardsRow extends StatelessWidget {
  const ProgressCardsRow({
    super.key,
    required this.items,
    required this.actions,
  });
  final List<ShelfItem> items;
  final ShelfActions actions;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    return SizedBox(
      height: 112 * scale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: KSpace.md),
        itemBuilder: (context, i) {
          final it = items[i];
          final c = it.subject == null ? fc.brand : fc.subject(it.subject!);
          final p = (it.progress ?? 0).clamp(0.0, 1.0);
          return Container(
            key: ValueKey('item-${it.id}'),
            width: 148,
            padding: const EdgeInsets.all(KSpace.md),
            decoration: BoxDecoration(
              color: fc.subjectTint(it.subject ?? FSubject.general),
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      it.subject?.icon ?? Icons.school_rounded,
                      size: 18,
                      color: c,
                    ),
                    const Spacer(),
                    Text(
                      '${(p * 100).round()}%',
                      style: FType.number(16, color: c),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  it.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FType.label.copyWith(color: fc.text),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(FRadius.pill),
                  child: LinearProgressIndicator(
                    value: p,
                    minHeight: 6,
                    backgroundColor: fc.surface,
                    color: c,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
