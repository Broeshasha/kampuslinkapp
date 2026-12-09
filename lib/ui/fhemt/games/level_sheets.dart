import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../data/games/game_bot.dart';
import '../../../data/games/world_builder.dart';
import '../../confetti.dart';
import '../games_strings.dart';
import '../play_strings.dart';
import '../look.dart';
import '../motion.dart' show Pressable, StaggeredEntrance;
import '../tokens.dart';
import 'robot.dart';
import 'world_map_view.dart' show modeIcon;

/// What the student picked before a game.
class LevelChoice {
  const LevelChoice({
    required this.length,
    required this.botLevel,
    this.quietBot = false,
    this.noTimer = false,
  });

  final GameLength length;
  final int botLevel;
  final bool quietBot, noTimer;
}

/// Before a level: what the mode is, the length, the labelled bot (a
/// suggested level, the student can change it: never forced), «quiet bot»
/// and «no timer».
class LevelStartSheet extends StatefulWidget {
  const LevelStartSheet({
    super.key,
    required this.title,
    required this.mode,
    required this.lengths,
    required this.initialLength,
    required this.suggestedBot,
    required this.onPlay,
    this.accent,
    this.showPersonality = false,
    this.showNoTimer = false,
    this.quietBot = false,
    this.noTimer = false,
  });

  final String title;
  final LevelMode mode;
  final List<GameLength> lengths;
  final GameLength initialLength;
  final int suggestedBot;
  final ValueChanged<LevelChoice> onPlay;
  final Color? accent;
  final bool showPersonality, showNoTimer, quietBot, noTimer;

  @override
  State<LevelStartSheet> createState() => _LevelStartSheetState();
}

class _LevelStartSheetState extends State<LevelStartSheet> {
  late GameLength _length = widget.initialLength;
  late int _bot = widget.suggestedBot;
  late bool _quiet = widget.quietBot;
  late bool _noTimer = widget.noTimer;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final a = widget.accent ?? fc.brand;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, KSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, style: FType.label.copyWith(color: fc.textSoft)),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(modeIcon(widget.mode), color: fc.readable(a)),
                const SizedBox(width: KSpace.sm),
                Expanded(child: Text(g.mode(widget.mode), style: FType.title.copyWith(color: fc.text))),
              ],
            ),
            const SizedBox(height: 4),
            Text(g.modeHow(widget.mode), style: FType.body.copyWith(color: fc.textSoft)),
            if (widget.lengths.length > 1) ...[
              const SizedBox(height: KSpace.md),
              Text(g.length, style: FType.label.copyWith(color: fc.textSoft)),
              const SizedBox(height: KSpace.xs),
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.xs,
                children: [
                  for (final l in widget.lengths)
                    ChoiceChip(
                      label: Text(g.lengthName(l)),
                      selected: l == _length,
                      onSelected: (_) => setState(() => _length = l),
                    ),
                ],
              ),
            ],
            const SizedBox(height: KSpace.md),
            Text(g.opponent, style: FType.label.copyWith(color: fc.textSoft)),
            const SizedBox(height: KSpace.xs),
            Container(
              padding: const EdgeInsets.all(KSpace.sm),
              decoration: BoxDecoration(
                color: fc.tint(fc.bot, 0.10),
                borderRadius: BorderRadius.circular(KRadius.card),
              ),
              child: Row(
                children: [
                  FhemtRobot(size: 44, level: _bot),
                  const SizedBox(width: KSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.botName(_bot), style: FType.bodyStrong.copyWith(color: fc.text)),
                        Text(
                          _bot == widget.suggestedBot ? '${g.suggested} · ${g.botIsProgram}' : g.botIsProgram,
                          style: FType.caption.copyWith(color: fc.textSoft),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: g.easierBot,
                    onPressed: _bot > GameBot.minLevel ? () => setState(() => _bot = (_bot - 5).clamp(1, 100)) : null,
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  IconButton(
                    tooltip: g.strongerBot,
                    onPressed: _bot < GameBot.maxLevel ? () => setState(() => _bot = (_bot + 5).clamp(1, 100)) : null,
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                ],
              ),
            ),
            if (widget.showPersonality)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _quiet,
                onChanged: (v) => setState(() => _quiet = v),
                title: Text(g.quietBot, style: FType.body.copyWith(color: fc.text)),
              ),
            if (widget.showNoTimer)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _noTimer,
                onChanged: (v) => setState(() => _noTimer = v),
                title: Text(g.noTimer, style: FType.body.copyWith(color: fc.text)),
              ),
            const SizedBox(height: KSpace.md),
            Pressable(
              child: FilledButton.icon(
                style: FhemtColors.mainButton(a, minimumSize: const Size.fromHeight(52)),
                onPressed: () => widget.onPlay(
                  LevelChoice(length: _length, botLevel: _bot, quietBot: _quiet, noTimer: _noTimer),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(g.play),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// After a level: stars, the result vs the bot (never mocking), points, the
/// 3rd-star rule, reactions, next steps.
class LevelResultView extends StatefulWidget {
  const LevelResultView({
    super.key,
    required this.stars,
    required this.gained,
    required this.right,
    required this.total,
    required this.points,
    required this.onMap,
    this.accent,
    this.botName,
    this.botLevel = 1,
    this.botScore = 0,
    this.won,
    this.thirdStarWaits = false,
    this.seenSome = false,
    this.botLine,
    this.reactions = false,
    this.onReaction,
    this.onNext,
    this.onAgain,
    this.onReview,
    this.onLockIn,
  });

  final int stars, gained, right, total, points, botLevel, botScore;
  final String? botName, botLine;
  final bool? won;
  final bool thirdStarWaits, seenSome, reactions;
  final Color? accent;
  final ValueChanged<int>? onReaction;
  final VoidCallback onMap;
  final VoidCallback? onNext, onAgain, onReview;

  /// «Lock it in: 1 min of cards?» (the chapter's swipe cards); null = none.
  final VoidCallback? onLockIn;

  @override
  State<LevelResultView> createState() => _LevelResultViewState();
}

class _LevelResultViewState extends State<LevelResultView> {
  int? _sent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final a = widget.accent ?? fc.brand;
    final hasBot = widget.botName != null;
    final title = !hasBot
        ? g.levelDone
        : switch (widget.won) {
            true => g.won,
            false => g.botWon,
            null => g.draw,
          };
    final celebrate = widget.gained > 0 || widget.won == true;
    return Stack(
      children: [
        AccentWash(
          accent: a,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(KSpace.xl),
              children: [
               for (final (i, c) in <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: i == 1 ? 12 : 0),
                        child: Icon(
                          i < widget.stars ? Icons.star_rounded : Icons.star_outline_rounded,
                          size: i == 1 ? 72 : 56,
                          color: i < widget.stars ? fc.xp : fc.hairline,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: KSpace.sm),
                Text(title, textAlign: TextAlign.center, style: FType.display.copyWith(color: fc.text)),
                const SizedBox(height: KSpace.sm),
                Text(
                  g.rightOf(widget.right, widget.total),
                  textAlign: TextAlign.center,
                  style: FType.headline.copyWith(color: fc.text),
                ),
                if (hasBot) ...[
                  const SizedBox(height: KSpace.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FhemtRobot(size: 28, level: widget.botLevel),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${widget.botName} · ${g.botRight(widget.botScore)}',
                          textAlign: TextAlign.center,
                          style: FType.body.copyWith(color: fc.textSoft),
                        ),
                      ),
                    ],
                  ),
                ],
                if (widget.points > 0) ...[
                  const SizedBox(height: KSpace.sm),
                  Text(
                    g.pointsGained(widget.points),
                    textAlign: TextAlign.center,
                    style: FType.number(20, color: fc.readable(fc.xp)),
                  ),
                ],
                if (widget.thirdStarWaits) ...[
                  const SizedBox(height: KSpace.sm),
                  _Note(icon: Icons.wb_twilight_rounded, text: g.thirdStarLater),
                ],
                if (widget.stars == 0) ...[
                  const SizedBox(height: KSpace.sm),
                  _Note(icon: Icons.info_outline_rounded, text: g.starHow),
                ],
                if (widget.seenSome) ...[
                  const SizedBox(height: KSpace.sm),
                  _Note(icon: Icons.history_rounded, text: g.seenFewerPoints),
                ],
                if (widget.botLine != null) ...[
                  const SizedBox(height: KSpace.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FhemtRobot(size: 32, level: widget.botLevel),
                      const SizedBox(width: KSpace.sm),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
                          decoration: BoxDecoration(
                            color: fc.tint(fc.bot, 0.14),
                            borderRadius: BorderRadius.circular(KRadius.card),
                          ),
                          child: Text(
                            _sent == null ? widget.botLine! : g.botThanks,
                            style: FType.body.copyWith(color: fc.text),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                // Reactions to the bot: one small link that opens the
                // fixed list (6 Dec: 1 main + 1 secondary button max).
                if (widget.reactions && _sent == null)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: PopupMenuButton<int>(
                      key: const ValueKey('result-react'),
                      tooltip: g.reactTitle,
                      onSelected: (i) {
                        setState(() => _sent = i);
                        widget.onReaction?.call(i);
                      },
                      itemBuilder: (_) => [
                        for (var i = 0; i < g.reactions.length; i++)
                          PopupMenuItem(value: i, child: Text(g.reactions[i])),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: KSpace.sm, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_reaction_outlined, size: 18, color: fc.brandText),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(g.reactTitle, style: FType.label.copyWith(color: fc.brandText)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: KSpace.xl),
                ..._actions(g, a),
               ].indexed)
                 // the result comes in line by line (still with reduce motion)
                 StaggeredEntrance(index: i, child: c),
              ],
            ),
          ),
        ),
        if (celebrate) const Positioned.fill(child: IgnorePointer(child: ConfettiBurst())),
      ],
    );
  }

  /// One main button + at most one secondary; the rest are small links.
  /// Main = next level (else play again). Secondary = review the lesson
  /// after 0 stars, else play again.
  List<Widget> _actions(GamesStrings g, Color a) {
    final w = widget;
    final review = w.onReview != null && w.stars == 0;
    final (String, VoidCallback)? main = w.onNext != null
        ? (g.nextLevel, w.onNext!)
        : w.onAgain != null
        ? (g.playAgain, w.onAgain!)
        : null;
    final again = w.onNext != null ? w.onAgain : null;
    final (String, VoidCallback)? second = review
        ? (g.reviewLesson, w.onReview!)
        : again != null
        ? (g.playAgain, again)
        : null;
    final links = <(String, VoidCallback)>[
      (g.backToMap, w.onMap),
      if (review && again != null) (g.playAgain, again),
    ];
    return [
      if (main != null)
        Pressable(
          child: FilledButton(
            style: FhemtColors.mainButton(a, minimumSize: const Size.fromHeight(52)),
            onPressed: main.$2,
            child: Text(main.$1),
          ),
        ),
      if (second != null) ...[
        const SizedBox(height: KSpace.sm),
        // the secondary: a soft tonal button (no outline)
        Pressable(
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.fc.tint(a, 0.12),
              foregroundColor: context.fc.readable(a),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: second.$2,
            child: Text(second.$1),
          ),
        ),
      ],
      const SizedBox(height: KSpace.xs),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final (label, tap) in links)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: tap,
              child: Text(label),
            ),
        ],
      ),
      if (w.onLockIn != null)
        Center(
          child: TextButton.icon(
            key: const ValueKey('lock-it-in'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: w.onLockIn,
            icon: const Icon(Icons.style_rounded),
            label: Text(
              PlayStrings.of(context).lockItIn,
              textAlign: TextAlign.center,
            ),
          ),
        ),
    ];
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      padding: const EdgeInsets.all(KSpace.sm),
      decoration: BoxDecoration(color: fc.surfaceSunken, borderRadius: BorderRadius.circular(KRadius.chip)),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fc.textSoft),
          const SizedBox(width: KSpace.sm),
          Expanded(child: Text(text, style: FType.caption.copyWith(color: fc.text))),
        ],
      ),
    );
  }
}
