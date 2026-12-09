import 'package:kampuslink/ui/fhemt/motion.dart' show WrongShake;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../haptics.dart';

import '../../../core/theme/tokens.dart';
import '../core/core_loop.dart' show GameFeedback, contentDirection;
import '../fhemt_strings.dart';
import '../look.dart';
import '../models.dart' show pickText;
import '../skeleton.dart';
import '../swipe.dart';
import '../tokens.dart';
import 'reels_models.dart';

/// Forced video state for the gallery / screenshots (real playback comes
/// with the video player in the wiring step).
enum VideoLook { auto, playing, cover, predict, stalled }

/// The Reels tab: a vertical feed of full-screen items. Works with zero
/// videos. Quiz items have the Daily 5 game feel (sounds, haptics, combo
/// across the feed).
class ReelsView extends StatefulWidget {
  const ReelsView({
    super.key,
    required this.items,
    this.net = Net.wifi,
    this.silent = false,
    this.initialPage = 0,
    this.videoLook = VideoLook.auto,
  });

  final List<ReelItem> items;
  final Net net;
  final bool silent;
  final int initialPage;
  final VideoLook videoLook;

  @override
  State<ReelsView> createState() => _ReelsViewState();
}

class _ReelsViewState extends State<ReelsView> {
  late final _page = PageController(initialPage: widget.initialPage);
  bool _sessionUnlocked = false;
  int _combo = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _answered(bool right) {
    setState(() => _combo = right ? _combo + 1 : 0);
    if (right && _combo >= 3) GameFeedback.combo();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: fc.bg,
      child: Stack(
        children: [
          SwipePager(
            label: 'reels',
            controller: _page,
            scrollDirection: Axis.vertical,
            itemCount: widget.items.length,
            itemBuilder: (context, i) {
              final item = widget.items[i];
              return _ReelFrame(
                item: item,
                child: switch (item.kind) {
                  ReelKind.quiz => ReelQuizCard(
                    item: item,
                    combo: _combo,
                    onAnswer: _answered,
                  ),
                  ReelKind.flash => ReelFlashCard(item: item),
                  ReelKind.carousel => ReelCarousel(item: item),
                  ReelKind.fact => ReelFactCard(item: item),
                  ReelKind.video => ReelVideo(
                    item: item,
                    decision: decidePlay(
                      net: widget.net,
                      cached: item.cached,
                      sessionUnlocked: _sessionUnlocked,
                      silent: widget.silent,
                    ),
                    look: widget.videoLook,
                    onUnlock: () => setState(() => _sessionUnlocked = true),
                  ),
                },
              );
            },
          ),
          Positioned(
            top: top + KSpace.sm,
            left: KSpace.lg,
            right: KSpace.lg,
            child: Row(
              children: [
                Text(s.tabReels, style: FType.title.copyWith(color: fc.text)),
                const Spacer(),
                if (widget.net == Net.offline)
                  Flexible(
                    child: StateNote(
                      kind: StateNoteKind.offline,
                      text: s.offlineSaved,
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

/// Full-screen frame in the item's subject colour, with a small subject
/// chip and the "swipe up" hint at the bottom.
class _ReelFrame extends StatelessWidget {
  const _ReelFrame({required this.item, required this.child});
  final ReelItem item;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final mq = MediaQuery.paddingOf(context);
    return AccentWash(
      accent: fc.subject(item.subject),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KSpace.lg,
          mq.top + 56,
          KSpace.lg,
          mq.bottom + 96,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  item.subject.icon,
                  size: 16,
                  color: fc.subject(item.subject),
                ),
                const SizedBox(width: 6),
                if (item.weakSpot)
                  Text(
                    s.weakSpot,
                    style: FType.label.copyWith(color: fc.readable(fc.warning)),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            Expanded(child: child),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.keyboard_arrow_up_rounded, color: fc.textFaint),
                  Text(
                    s.swipeUp,
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _t(Map<String, dynamic> d, String k, String lang) =>
    pickText(d[k], lang);

/// A quiz item with the game feel; [combo] counts across the feed.
class ReelQuizCard extends StatefulWidget {
  const ReelQuizCard({
    super.key,
    required this.item,
    required this.combo,
    this.onAnswer,
  });

  final ReelItem item;
  final int combo;
  final ValueChanged<bool>? onAnswer;

  @override
  State<ReelQuizCard> createState() => _ReelQuizCardState();
}

class _ReelQuizCardState extends State<ReelQuizCard> {
  late int? _picked = widget.item.data['picked'] as int?;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final d = widget.item.data;
    final options = [
      for (final o in (d['options'] as List? ?? const [])) pickText(o, s.lang),
    ];
    final correct = d['correct'] as int? ?? 0;
    final answered = _picked != null;
    final right = _picked == correct;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (d['after_video'] == true)
          Text(
            s.afterVideoQuiz,
            style: FType.label.copyWith(
              color: fc.subject(widget.item.subject),
            ),
          ),
        if (answered && right && widget.combo >= 3)
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: KSpace.sm),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: fc.tint(fc.xp, 0.3),
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                s.combo(widget.combo),
                style: FType.label.copyWith(color: fc.readable(fc.xp)),
              ),
            ),
          ),
        const SizedBox(height: KSpace.sm),
        Text(
          _t(d, 'question', s.lang),
          style: FType.title.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.lg),
        for (var i = 0; i < options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: WrongShake(
      active: answered && i == _picked && !right,
      child: Material(
              color: answered && i == correct
                  ? fc.tint(fc.success, 0.2)
                  : answered && i == _picked
                  ? fc.tint(fc.wrong, 0.18)
                  : fc.surface,
              borderRadius: BorderRadius.circular(KRadius.button),
              child: InkWell(
                borderRadius: BorderRadius.circular(KRadius.button),
                onTap: answered
                    ? null
                    : () {
                        final ok = i == correct;
                        ok ? GameFeedback.right() : GameFeedback.wrong();
                        setState(() => _picked = i);
                        widget.onAnswer?.call(ok);
                      },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          options[i],
                          style: FType.bodyStrong.copyWith(color: fc.text),
                        ),
                      ),
                      if (answered && i == correct)
                        Icon(Icons.check_circle_rounded, color: fc.success),
                      if (answered && i == _picked && !right)
                        Icon(Icons.cancel_rounded, color: fc.wrong),
                    ],
                  ),
                ),
              ),
            ),
    ),
          ),
        if (answered && _t(d, 'solution', s.lang).isNotEmpty) ...[
          const SizedBox(height: KSpace.sm),
          Text(s.solution, style: FType.label.copyWith(color: fc.textSoft)),
          Text(
            _t(d, 'solution', s.lang),
            style: FType.body.copyWith(color: fc.text),
          ),
        ],
      ],
    );
  }
}

/// Flash card: tap to flip (instant with reduce motion).
class ReelFlashCard extends StatefulWidget {
  const ReelFlashCard({super.key, required this.item});
  final ReelItem item;

  @override
  State<ReelFlashCard> createState() => _ReelFlashCardState();
}

class _ReelFlashCardState extends State<ReelFlashCard> {
  late bool _back = widget.item.data['show_back'] == true;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final a = fc.subject(widget.item.subject);
    final text = _t(widget.item.data, _back ? 'back' : 'front', s.lang);
    return GestureDetector(
      onTap: () {
        Haptics.selection();
        setState(() => _back = !_back);
      },
      child: TweenAnimationBuilder<double>(
        key: ValueKey(_back),
        tween: Tween(begin: look.animate ? math.pi / 2 : 0, end: 0),
        duration: look.d(FMotion.normal),
        builder: (context, angle, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.001)
            ..rotateY(angle),
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.all(KSpace.xl),
          decoration: BoxDecoration(
            color: _back ? fc.tint(a, 0.22) : fc.surface,
            borderRadius: BorderRadius.circular(KRadius.sheet),
            border: Border.all(color: fc.tint(a, 0.5)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.style_rounded, color: fc.readable(a)),
                  const SizedBox(width: 6),
                  Text(
                    s.flashCard,
                    style: FType.label.copyWith(color: fc.readable(a)),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                text,
                textAlign: TextAlign.center,
                textDirection: contentDirection(text),
                style: (_back ? FType.headline : FType.title).copyWith(
                  color: fc.text,
                ),
              ),
              const Spacer(),
              Text(
                s.tapToFlip,
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short summary in 3-4 swipeable slides.
class ReelCarousel extends StatefulWidget {
  const ReelCarousel({super.key, required this.item});
  final ReelItem item;

  @override
  State<ReelCarousel> createState() => _ReelCarouselState();
}

class _ReelCarouselState extends State<ReelCarousel> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(widget.item.subject);
    final slides = [
      for (final x in (widget.item.data['slides'] as List? ?? const []))
        pickText(x, s.lang),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.summaryCard, style: FType.label.copyWith(color: fc.readable(a))),
        Text(
          _t(widget.item.data, 'title', s.lang),
          style: FType.title.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.md),
        Expanded(
          child: PageView.builder(
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (context, i) => Container(
              margin: const EdgeInsetsDirectional.only(end: KSpace.sm),
              padding: const EdgeInsets.all(KSpace.xl),
              decoration: BoxDecoration(
                color: fc.surface,
                borderRadius: BorderRadius.circular(KRadius.sheet),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}/${slides.length}',
                    style: FType.number(14, color: fc.readable(a)),
                  ),
                  const SizedBox(height: KSpace.md),
                  Text(
                    slides[i],
                    style: FType.headline.copyWith(color: fc.text),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: KSpace.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < slides.length; i++)
              Container(
                width: i == _i ? 18 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: i == _i ? fc.text : fc.textFaint,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// «هل تعلم؟» card.
class ReelFactCard extends StatelessWidget {
  const ReelFactCard({super.key, required this.item});
  final ReelItem item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(item.subject);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.lightbulb_rounded, size: 56, color: fc.readable(a)),
        const SizedBox(height: KSpace.md),
        Text(
          s.didYouKnow,
          textAlign: TextAlign.center,
          style: FType.title.copyWith(color: fc.readable(a)),
        ),
        const SizedBox(height: KSpace.lg),
        Text(
          _t(item.data, 'text', s.lang),
          textAlign: TextAlign.center,
          style: FType.headline.copyWith(
            color: fc.text,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// A video item: cover on mobile data (play + size), playing with
/// captions (full when silent, keywords with sound), pause point for
/// "predict" videos, "read it instead" after a stall over 4 s. Look only:
/// the player is wired with video_player/HLS later.
class ReelVideo extends StatefulWidget {
  const ReelVideo({
    super.key,
    required this.item,
    required this.decision,
    this.look = VideoLook.auto,
    this.onUnlock,
  });

  final ReelItem item;
  final PlayDecision decision;
  final VideoLook look;
  final VoidCallback? onUnlock;

  @override
  State<ReelVideo> createState() => _ReelVideoState();
}

class _ReelVideoState extends State<ReelVideo> {
  late bool _cover =
      widget.look == VideoLook.cover ||
      (widget.look == VideoLook.auto && widget.decision.showCover);
  int? _predicted;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final d = widget.item.data;
    final a = fc.subject(widget.item.subject);
    final stalled = widget.look == VideoLook.stalled;
    final predict = widget.look == VideoLook.predict && d['style'] == 'predict';
    if (stalled) return _ReadInstead(item: widget.item);
    final seconds = d['seconds'] as int? ?? 45;
    final captions = widget.decision.fullCaptions
        ? [
            for (final c in (d['captions'] as List? ?? const []))
              pickText(c, s.lang),
          ]
        : [
            for (final c in (d['keywords'] as List? ?? const []))
              pickText(c, s.lang),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t(d, 'title', s.lang),
          style: FType.headline.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.sm),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(KRadius.sheet),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Cover image (~15 KB on the CDN); drawn here.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        a,
                        HSLColor.fromColor(a).withLightness(0.12).toColor(),
                      ],
                    ),
                  ),
                  child: Icon(
                    widget.item.subject.icon,
                    size: 120,
                    color: FPalette.white.withValues(alpha: 0.18),
                  ),
                ),
                if (widget.item.cached)
                  PositionedDirectional(
                    top: KSpace.md,
                    start: KSpace.md,
                    child: _Badge(
                      icon: Icons.offline_pin_rounded,
                      text: s.savedOnPhone,
                    ),
                  ),
                if (_cover)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: FPalette.white,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              setState(() => _cover = false);
                              widget.onUnlock?.call();
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(18),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: 44,
                                color: FPalette.ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: KSpace.sm),
                        _Badge(
                          icon: Icons.signal_cellular_alt_rounded,
                          text: s.onDataSize(
                            '${(d['size_mb'] as num? ?? 1.5).toStringAsFixed(1)} MB',
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  // Progress bar + captions.
                  Positioned(
                    left: KSpace.md,
                    right: KSpace.md,
                    bottom: KSpace.md,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (captions.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: FPalette.shade.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              captions.first,
                              textAlign: TextAlign.center,
                              style: FType.bodyStrong.copyWith(
                                color: FPalette.white,
                              ),
                            ),
                          ),
                        const SizedBox(height: KSpace.sm),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: predict
                                      ? (d['pause_at'] as int? ?? 20) / seconds
                                      : 0.35,
                                  minHeight: 3,
                                  backgroundColor: FPalette.white.withValues(alpha: 0.24),
                                  color: FPalette.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: KSpace.sm),
                            Text(
                              '0:${seconds.toString().padLeft(2, '0')}',
                              style: FType.number(12, color: FPalette.white),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (predict)
                    Positioned.fill(
                      child: ColoredBox(
                        color: FPalette.shade.withValues(alpha: 0.7),
                        child: Padding(
                          padding: const EdgeInsets.all(KSpace.lg),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Icon(
                                Icons.pause_circle_rounded,
                                size: 40,
                                color: FPalette.white.withValues(alpha: 0.9),
                              ),
                              const SizedBox(height: KSpace.sm),
                              Text(
                                s.predictNext,
                                textAlign: TextAlign.center,
                                style: FType.headline.copyWith(
                                  color: FPalette.white,
                                ),
                              ),
                              Text(
                                _t(d, 'pause_question', s.lang),
                                textAlign: TextAlign.center,
                                style: FType.body.copyWith(color: FPalette.white),
                              ),
                              const SizedBox(height: KSpace.md),
                              for (final (i, o) in [
                                for (final x
                                    in (d['pause_options'] as List? ??
                                        const []))
                                  pickText(x, s.lang),
                              ].indexed)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: KSpace.sm,
                                  ),
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: FPalette.white,
                                      side: BorderSide(
                                        color: _predicted == i
                                            ? FPalette.white
                                            : FPalette.white.withValues(alpha: 0.38),
                                        width: _predicted == i ? 2 : 1,
                                      ),
                                    ),
                                    onPressed: () =>
                                        setState(() => _predicted = i),
                                    child: Text(o),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: FPalette.shade.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(FRadius.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: FPalette.white),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FType.caption.copyWith(color: FPalette.white),
          ),
        ),
      ],
    ),
  );
}

/// After a stall over 4 s: the script + key frames as a card; the quiz
/// after the video still works.
class _ReadInstead extends StatelessWidget {
  const _ReadInstead({required this.item});
  final ReelItem item;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(item.subject);
    final script = [
      for (final x in (item.data['script'] as List? ?? const []))
        pickText(x, s.lang),
    ];
    final frames = [
      for (final x in (item.data['frames'] as List? ?? const []))
        pickText(x, s.lang),
    ];
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          padding: const EdgeInsets.all(KSpace.md),
          decoration: BoxDecoration(
            color: fc.tint(fc.warning, 0.16),
            borderRadius: BorderRadius.circular(KRadius.card),
          ),
          child: Row(
            children: [
              Icon(Icons.menu_book_rounded, color: fc.readable(fc.warning)),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: Text(
                  s.readInstead,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.md),
        Text(
          _t(item.data, 'title', s.lang),
          style: FType.headline.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.sm),
        for (final line in script)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.xs),
            child: Text(line, style: FType.body.copyWith(color: fc.text)),
          ),
        const SizedBox(height: KSpace.md),
        Text(s.keyFrames, style: FType.label.copyWith(color: fc.textSoft)),
        const SizedBox(height: KSpace.sm),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: KSpace.sm,
          crossAxisSpacing: KSpace.sm,
          childAspectRatio: 1.4,
          children: [
            for (final (i, f) in frames.indexed)
              Container(
                padding: const EdgeInsets.all(KSpace.sm),
                decoration: BoxDecoration(
                  color: fc.tint(a, 0.18),
                  borderRadius: BorderRadius.circular(KRadius.chip),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}',
                      style: FType.number(14, color: fc.readable(a)),
                    ),
                    const Spacer(),
                    Text(
                      f,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: FType.caption.copyWith(color: fc.text),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
