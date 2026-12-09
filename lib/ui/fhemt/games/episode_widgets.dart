import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../render/math_text.dart';
import '../core/core_loop.dart' show contentDirection;
import '../games_strings.dart';
import '../look.dart';
import '../report_button.dart';
import '../skeleton.dart' show SkeletonBlock, SkeletonShimmer;
import '../swipe.dart';
import '../tokens.dart';

/// Top of a lesson (switch p2_episode_cards): its flash cards + a
/// 5-question game that earns stars on its map level.
class EpisodeTopCard extends StatelessWidget {
  const EpisodeTopCard({
    super.key,
    required this.accent,
    required this.cardCount,
    this.onOpenCards,
    this.onPlay,
  });

  final Color accent;
  final int cardCount;
  final VoidCallback? onOpenCards, onPlay;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    return Container(
      padding: const EdgeInsets.all(KSpace.sm),
      decoration: BoxDecoration(
        color: fc.tint(accent, 0.12),
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: KSpace.xs,
              bottom: KSpace.xs,
            ),
            child: Text(
              g.thisEpisode,
              style: FType.label.copyWith(color: fc.readable(accent)),
            ),
          ),
          if (onOpenCards != null)
            _Action(
              icon: Icons.style_rounded,
              title: g.openCards,
              sub: g.cards(cardCount),
              accent: accent,
              onTap: onOpenCards!,
            ),
          if (onOpenCards != null && onPlay != null)
            const SizedBox(height: KSpace.xs),
          if (onPlay != null)
            _Action(
              icon: Icons.sports_esports_rounded,
              title: g.playEpisode,
              sub: g.playEpisodeSub,
              accent: accent,
              onTap: onPlay!,
            ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.title,
    required this.sub,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title, sub;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.chip),
      child: InkWell(
        borderRadius: BorderRadius.circular(KRadius.chip),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.sm,
            ),
            child: Row(
              children: [
                Icon(icon, color: fc.readable(accent)),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                      Text(
                        sub,
                        style: FType.caption.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                ),
                Icon(
                  rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: fc.textSoft,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// End of a lesson: «Test yourself now» (the episode game).
class TestYourselfButton extends StatelessWidget {
  const TestYourselfButton({
    super.key,
    required this.accent,
    required this.onTap,
  });

  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = GamesStrings.of(context);
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: BorderSide(color: accent),
          minimumSize: const Size.fromHeight(48),
        ),
        onPressed: onTap,
        icon: const Icon(Icons.sports_esports_rounded),
        label: Text(g.testYourself),
      ),
    );
  }
}

/// The flash cards of one episode: tap to flip, swipe for the next.
class EpisodeCardsView extends StatefulWidget {
  const EpisodeCardsView({
    super.key,
    required this.cards,
    required this.accent,
    required this.onDone,
    this.onReport,
  });

  /// «⋯ / Report a mistake» on the card shown (its index; null = none).
  final ValueChanged<int>? onReport;

  final List<({String front, String back})> cards;
  final Color accent;
  final VoidCallback onDone;

  @override
  State<EpisodeCardsView> createState() => _EpisodeCardsViewState();
}

class _EpisodeCardsViewState extends State<EpisodeCardsView> {
  final _pages = PageController();

  /// The card under the finger: only the counter and the button listen
  /// (swipe kit, founder 9 Dec: no rebuild of the cards mid-swipe).
  final _at = ValueNotifier<int>(0);
  final _flipped = <int>{};

  @override
  void dispose() {
    _pages.dispose();
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final n = widget.cards.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.lg,
            vertical: KSpace.sm,
          ),
          child: Row(
            children: [
              // keeps the counter centred when the report entry shows
              if (widget.onReport != null) const SizedBox(width: 48),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: _at,
                  builder: (context, at, _) => Text(
                    g.cardOf(at + 1, n),
                    textAlign: TextAlign.center,
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ),
              ),
              if (widget.onReport != null)
                ReportMistakeButton(
                  onReport: () => widget.onReport!(_at.value),
                ),
            ],
          ),
        ),
        Expanded(
          child: SwipePager(
            label: 'episode',
            controller: _pages,
            itemCount: n,
            onPageChanged: (i) => _at.value = i,
            itemBuilder: (context, i) => SwipeSlot(
              index: i,
              builder: (context) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.lg,
                  vertical: KSpace.sm,
                ),
                child: _FlipCard(
                  front: widget.cards[i].front,
                  back: widget.cards[i].back,
                  accent: widget.accent,
                  flipped: _flipped.contains(i),
                  onTap: () => setState(
                    () => _flipped.contains(i)
                        ? _flipped.remove(i)
                        : _flipped.add(i),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            KSpace.lg,
            KSpace.sm,
            KSpace.lg,
            KSpace.lg + MediaQuery.paddingOf(context).bottom,
          ),
          child: ValueListenableBuilder<int>(
            valueListenable: _at,
            builder: (context, at, _) {
              final last = at >= n - 1;
              return FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(widget.accent),
                  foregroundColor: FhemtColors.onMain,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: last
                    ? widget.onDone
                    : () => _pages.nextPage(
                        duration: FhemtLook.of(context).d(FMotion.normal),
                        curve: FMotion.curveIn,
                      ),
                child: Text(last ? g.done : g.next),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The episode cards loading (no spinner): the counter, one card, the
/// button, as still shapes under one shimmer.
class EpisodeCardsSkeleton extends StatelessWidget {
  const EpisodeCardsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SkeletonShimmer(
    key: const ValueKey('episode-cards-skeleton'),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        KSpace.lg,
        KSpace.md,
        KSpace.lg,
        KSpace.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: const Column(
        children: [
          SkeletonBlock(width: 72, height: 14),
          SizedBox(height: KSpace.md),
          Expanded(
            child: SkeletonBlock(height: double.infinity, radius: KRadius.sheet),
          ),
          SizedBox(height: KSpace.md),
          SkeletonBlock(height: 52, radius: KRadius.button),
        ],
      ),
    ),
  );
}

/// One flash card. Front: the question + «Tap to see the answer»; tap ->
/// a visible 3D flip (0.5 s; instant with reduce motion) -> back: "Answer"
/// + the answer + «Tap to flip back»; tap again flips it back.
class _FlipCard extends StatelessWidget {
  const _FlipCard({
    required this.front,
    required this.back,
    required this.accent,
    required this.flipped,
    required this.onTap,
  });

  final String front, back;
  final Color accent;
  final bool flipped;
  final VoidCallback onTap;

  static const flipTime = Duration(milliseconds: 500);

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final look = FhemtLook.of(context);
    final ink = fc.readable(accent);
    return Semantics(
      button: true,
      label: flipped ? g.tapToFlipBack : g.tapToFlip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: flipped ? 1 : 0),
          duration: look.d(flipTime),
          curve: Curves.easeInOutCubic,
          builder: (context, t, child) {
            final angle = t * math.pi;
            final showBack = t >= 0.5;
            final hint = showBack ? g.tapToFlipBack : g.tapToFlip;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(showBack ? angle - math.pi : angle),
              child: Container(
                key: ValueKey(showBack ? 'card-back' : 'card-front'),
                padding: const EdgeInsets.all(KSpace.lg),
                decoration: BoxDecoration(
                  color: showBack ? fc.tint(accent, 0.16) : fc.surface,
                  borderRadius: BorderRadius.circular(KRadius.card),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.5),
                    width: 2,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showBack)
                      Text(
                        g.answer,
                        textAlign: TextAlign.center,
                        style: FType.label.copyWith(color: ink),
                      ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Directionality(
                            textDirection: contentDirection(
                              showBack ? back : front,
                            ),
                            child: MathText(
                              showBack ? back : front,
                              textAlign: TextAlign.center,
                              style: (showBack ? FType.body : FType.headline)
                                  .copyWith(color: fc.text),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: KSpace.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          showBack
                              ? Icons.flip_rounded
                              : Icons.touch_app_rounded,
                          size: 20,
                          color: ink,
                        ),
                        const SizedBox(width: KSpace.xs),
                        Flexible(
                          child: Text(
                            hint,
                            textAlign: TextAlign.center,
                            style: FType.bodyStrong.copyWith(color: ink),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Home (switch p2_world_map): ONE slim row back to the last level played
/// (founder, build 15): icon · "Continue: (world) · Level N" · chevron.
class ContinuePlayingCard extends StatelessWidget {
  const ContinuePlayingCard({
    super.key,
    required this.subject,
    required this.worldNumber,
    required this.worldTitle,
    required this.level,
    required this.onTap,
  });

  final FSubject subject;
  final int worldNumber, level;
  final String worldTitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final a = fc.subject(subject);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final world = worldTitle.isEmpty ? g.world(worldNumber) : worldTitle;
    final style = FType.bodyStrong.copyWith(color: fc.text);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.chip),
        child: InkWell(
          key: const ValueKey('continue-playing'),
          borderRadius: BorderRadius.circular(KRadius.chip),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.xs,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KRadius.chip),
              border: Border.all(color: a.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: a, shape: BoxShape.circle),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 20,
                    color: FhemtColors.onColor(a),
                  ),
                ),
                const SizedBox(width: KSpace.md),
                // two lines (founder 5 Dec: an Arabic world title inside a
                // French row left a wide gap and was cut at the wrong end):
                // "Continue · Level N" in the UI direction, then the world
                // title on its own line in ITS direction, aligned to the
                // UI's start edge and cut at its own end.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${g.continueShort} · ${g.level(level)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FType.label.copyWith(color: a),
                      ),
                      MathText(
                        world,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: contentDirection(world),
                        textAlign: rtl ? TextAlign.right : TextAlign.left,
                        style: style,
                      ),
                    ],
                  ),
                ),
                Icon(
                  rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: fc.textSoft,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
