import 'package:kampuslink/ui/fhemt/motion.dart' show WrongShake;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../ui/fhemt/haptics.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/learning/option_order.dart';
import '../../data/reels/reel.dart';
import '../../l10n/app_localizations.dart';
import '../../render/block_style.dart';
import '../../render/rich_block_text.dart';
import '../../ui/fhemt/core/core_loop.dart' show GameFeedback, contentDirection;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/tokens.dart';

/// The language that lays out [text]: Arabic letters = RTL whatever the
/// app language (an Arabic card in the French app stays right to left).
String reelLanguageFor(String text, String language) =>
    contentDirection(text) == TextDirection.rtl
    ? 'ar'
    : (language == 'ar' ? 'fr' : language);

/// Lesson text (maths, bold...) laid out by its own content ([text]).
BlockStyle reelTextStyle(
  BuildContext context,
  String text,
  String contentLanguage, {
  double scale = 1.05,
  FontWeight? weight,
}) {
  final language = reelLanguageFor(text, contentLanguage);
  final base = Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
  return BlockStyle(
    language: language,
    scale: scale,
    kc: context.kc,
    labels: lookupAppLocalizations(
      Locale(const ['ar', 'fr', 'en'].contains(language) ? language : 'fr'),
    ),
    base: weight == null ? base : base.copyWith(fontWeight: weight),
  );
}

/// The card surface every reel sits on: one shape, one padding, so the feed
/// reads as one design. [tint] fills it (the back of a flash card).
class ReelSurface extends StatelessWidget {
  const ReelSurface({super.key, required this.child, this.tint});

  final Widget child;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint ?? fc.surface,
        borderRadius: BorderRadius.circular(KRadius.sheet),
        boxShadow: FhemtLook.of(context).glow ? FElev.float(fc) : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KRadius.sheet),
        child: child,
      ),
    );
  }
}

/// Content that is centred when short and scrolls when long (text x1.3 on a
/// 320 dp phone). A short card does not take the drag: the feed swipes.
class _FitOrScroll extends StatelessWidget {
  const _FitOrScroll({required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      padding: padding ?? const EdgeInsets.all(KSpace.xl),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: math.max(0, box.maxHeight - KSpace.xl * 2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// Small coloured label at the top of a card («Flash card», «Question»).
class _KindLabel extends StatelessWidget {
  const _KindLabel({required this.icon, required this.text, required this.a});

  final IconData icon;
  final String text;
  final Color a;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Row(
      children: [
        Icon(icon, size: 18, color: fc.readable(a)),
        const SizedBox(width: KSpace.xs + 2),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FType.label.copyWith(color: fc.readable(a)),
          ),
        ),
      ],
    );
  }
}

/// Flash card: tap to flip (a quarter turn, instant with reduce motion),
/// then «Again» / «I knew it». [saved] = what the student already chose
/// (1 knew it, 0 again): the card opens on its back with the choice shown.
class FlashReelCard extends StatefulWidget {
  const FlashReelCard({
    super.key,
    required this.reel,
    required this.accent,
    required this.onAnswer,
    this.saved,
    this.onNext,
  });

  final FlashReel reel;
  final VoidCallback? onNext;
  final Color accent;
  final int? saved;
  final ValueChanged<bool> onAnswer;

  @override
  State<FlashReelCard> createState() => _FlashReelCardState();
}

class _FlashReelCardState extends State<FlashReelCard> {
  late bool _back = widget.saved != null;
  late int? _choice = widget.saved;

  /// The quarter turn plays on a tap only: a card built ahead of the swipe
  /// (off screen) does not animate for nothing (swipe kit, founder 9 Dec).
  bool _turned = false;

  @override
  void didUpdateWidget(FlashReelCard old) {
    super.didUpdateWidget(old);
    // the phone's saved answers arrive after the first frame
    if (_choice == null && widget.saved != null) {
      _choice = widget.saved;
      _back = true;
    }
  }

  void _flip() {
    Haptics.selection();
    setState(() {
      _back = !_back;
      _turned = true;
    });
  }

  void _answer(bool knewIt) {
    if (_choice != null) return;
    knewIt ? GameFeedback.right() : Haptics.light();
    setState(() => _choice = knewIt ? 1 : 0);
    widget.onAnswer(knewIt);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final l10n = AppLocalizations.of(context);
    final s = FhemtStrings.of(context);
    final sh = ShellStrings.of(context);
    final a = widget.accent;
    final r = widget.reel;
    final style = reelTextStyle(
      context,
      _back ? r.back : r.front,
      r.language,
      scale: _back ? 1.1 : 1.2,
      weight: _back ? FontWeight.w600 : FontWeight.w700,
    );
    final face = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.xl,
            KSpace.lg,
            KSpace.xl,
            0,
          ),
          child: _KindLabel(icon: Icons.style_rounded, text: s.flashCard, a: a),
        ),
        Expanded(
          child: _FitOrScroll(
            children: [
              Directionality(
                textDirection: style.direction,
                child: RichBlockText(
                  text: _back ? r.back : r.front,
                  style: style,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.lg,
            0,
            KSpace.lg,
            KSpace.lg,
          ),
          child: !_back
              ? Row(
                  key: const ValueKey('reel-flip-hint'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.touch_app_rounded, size: 18, color: fc.textSoft),
                    const SizedBox(width: KSpace.xs),
                    Flexible(
                      child: Text(
                        l10n.tapToFlip,
                        textAlign: TextAlign.center,
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                    ),
                  ],
                )
              : _choice != null
              ? _SavedLine(
                  icon: _choice == 1
                      ? Icons.check_circle_rounded
                      : Icons.replay_rounded,
                  color: _choice == 1 ? fc.success : fc.textSoft,
                  text:
                      '${_choice == 1 ? l10n.knewIt : l10n.again} · ${sh.reelAnswerSaved}',
                  onNext: widget.onNext,
                )
              : Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('reel-again'),
                        onPressed: () => _answer(false),
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(l10n.again, textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('reel-knew'),
                        onPressed: () => _answer(true),
                        icon: const Icon(Icons.check_rounded),
                        label: Text(l10n.knewIt, textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
    return TweenAnimationBuilder<double>(
      key: ValueKey(_back),
      // lite / reduce motion: the other face at once
      tween: Tween(
        begin: _turned && look.animate && !look.lite ? math.pi / 2 : 0,
        end: 0,
      ),
      duration: !_turned || look.lite ? Duration.zero : look.d(FMotion.normal),
      curve: FMotion.curveIn,
      builder: (context, angle, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateY(angle),
        child: child,
      ),
      // C10 (founder 6 Dec): the WHOLE card is the tap target (the hint line
      // «Tap to see the answer» and the label were outside it before). The
      // answer buttons on the back keep their own taps (they win the tap).
      child: Semantics(
        button: true,
        hint: l10n.tapToFlip,
        child: GestureDetector(
          key: const ValueKey('reel-flip'),
          behavior: HitTestBehavior.opaque,
          onTap: _flip,
          child: ReelSurface(
            tint: _back ? fc.tint(a, 0.2) : null,
            child: face,
          ),
        ),
      ),
    );
  }
}

/// A lesson question: one tap answers (right / wrong colours AND icons),
/// then the explanation. [saved] = the option chosen before.
class QuestionReelCard extends StatefulWidget {
  const QuestionReelCard({
    super.key,
    required this.reel,
    required this.accent,
    required this.onAnswer,
    this.saved,
    this.onNext,
    this.seed = '',
  });

  /// Per student: the options are shown shuffled; [saved] and [onAnswer]
  /// always carry the ORIGINAL index.
  final String seed;
  final QuestionReel reel;
  final VoidCallback? onNext;
  final Color accent;
  final int? saved;
  final ValueChanged<int> onAnswer;

  @override
  State<QuestionReelCard> createState() => _QuestionReelCardState();
}

class _QuestionReelCardState extends State<QuestionReelCard> {
  /// Shown slot -> original index, fixed while the card lives.
  late final List<int> _order = optionOrder(
    widget.reel.questionId,
    widget.seed,
    widget.reel.options.length,
    options: widget.reel.options,
  );
  late int? _picked = widget.saved;

  @override
  void didUpdateWidget(QuestionReelCard old) {
    super.didUpdateWidget(old);
    if (_picked == null && widget.saved != null) _picked = widget.saved;
  }

  void _pick(int i) {
    if (_picked != null) return;
    i == widget.reel.correct ? GameFeedback.right() : GameFeedback.wrong();
    setState(() => _picked = i);
    widget.onAnswer(i);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final l10n = AppLocalizations.of(context);
    final sh = ShellStrings.of(context);
    final r = widget.reel;
    final a = widget.accent;
    final picked = _picked;
    final right = picked == r.correct;
    final prompt = reelTextStyle(
      context,
      r.prompt,
      r.language,
      scale: 1.12,
      weight: FontWeight.w700,
    );
    return ReelSurface(
      child: _FitOrScroll(
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          _KindLabel(icon: Icons.quiz_rounded, text: sh.reelQuestion, a: a),
          const SizedBox(height: KSpace.md),
          Directionality(
            textDirection: prompt.direction,
            child: RichBlockText(text: r.prompt, style: prompt),
          ),
          const SizedBox(height: KSpace.lg),
          for (final (slot, i) in _order.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: _Option(
                index: i,
                slot: slot,
                text: r.options[i],
                style: reelTextStyle(context, r.options[i], r.language),
                accent: a,
                state: picked == null
                    ? _OptState.open
                    : i == r.correct
                    ? _OptState.right
                    : i == picked
                    ? _OptState.wrong
                    : _OptState.off,
                onTap: picked == null ? () => _pick(i) : null,
              ),
            ),
          if (picked != null) ...[
            const SizedBox(height: KSpace.xs),
            _SavedLine(
              icon: right ? Icons.check_circle_rounded : Icons.info_rounded,
              color: right ? fc.success : fc.warning,
              text:
                  '${right ? l10n.quickRight : l10n.quickWrong} '
                  '· ${sh.reelAnswerSaved}',
              onNext: widget.onNext,
            ),
            if (r.explanation.isNotEmpty) ...[
              const SizedBox(height: KSpace.md),
              Container(
                padding: const EdgeInsets.all(KSpace.md),
                decoration: BoxDecoration(
                  color: fc.surfaceSunken,
                  borderRadius: BorderRadius.circular(KRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      sh.reelExplanation,
                      style: FType.label.copyWith(color: fc.textSoft),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Builder(
                      builder: (context) {
                        final e = reelTextStyle(
                          context,
                          r.explanation,
                          r.language,
                        );
                        return Directionality(
                          textDirection: e.direction,
                          child: RichBlockText(text: r.explanation, style: e),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

enum _OptState { open, right, wrong, off }

class _Option extends StatelessWidget {
  const _Option({
    required this.index,
    required this.slot,
    required this.text,
    required this.style,
    required this.accent,
    required this.state,
    this.onTap,
  });

  /// [index] = the option in the source, [slot] = its place on screen.
  final int index, slot;
  final String text;
  final BlockStyle style;
  final Color accent;
  final _OptState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final (Color bg, Color mark) = switch (state) {
      _OptState.right => (fc.tint(fc.success, 0.22), fc.success),
      _OptState.wrong => (fc.tint(fc.wrong, 0.2), fc.wrong),
      _OptState.off => (fc.surfaceSunken, fc.textFaint),
      _OptState.open => (fc.surfaceSunken, fc.readable(accent)),
    };
    return WrongShake(
      active: state == _OptState.wrong,
      child: AnimatedContainer(
      duration: look.d(FMotion.fast),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KRadius.button),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('reel-opt-$index'),
          borderRadius: BorderRadius.circular(KRadius.button),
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
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: mark, width: 1.5),
                    ),
                    child: Text(
                      '${slot + 1}',
                      style: FType.number(13, color: mark),
                    ),
                  ),
                  const SizedBox(width: KSpace.md),
                  Expanded(
                    child: Directionality(
                      textDirection: style.direction,
                      child: RichBlockText(text: text, style: style),
                    ),
                  ),
                  if (state == _OptState.right)
                    Icon(Icons.check_circle_rounded, color: fc.success)
                  else if (state == _OptState.wrong)
                    Icon(Icons.cancel_rounded, color: fc.wrong),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _SavedLine extends StatelessWidget {
  const _SavedLine({
    required this.icon,
    required this.color,
    required this.text,
    this.onNext,
  });

  final IconData icon;
  final Color color;
  final String text;

  /// «Next»: a long card scrolls inside, so the swipe alone is not enough.
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final line = Row(
      key: const ValueKey('reel-saved'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: KSpace.sm),
        Expanded(
          child: Text(text, style: FType.small.copyWith(color: fc.text)),
        ),
      ],
    );
    if (onNext == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line,
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            key: const ValueKey('reel-next'),
            onPressed: onNext,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            label: Text(ShellStrings.of(context).reelNext),
          ),
        ),
      ],
    );
  }
}

/// The honest end of the feed: no endless repeats.
class ReelsEndCard extends StatelessWidget {
  const ReelsEndCard({super.key, required this.onStudy, this.onRestart});

  final VoidCallback onStudy;
  final VoidCallback? onRestart;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final sh = ShellStrings.of(context);
    return ReelSurface(
      child: _FitOrScroll(
        children: [
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fc.tint(fc.brand, 0.22),
              ),
              child: Icon(
                Icons.task_alt_rounded,
                size: 36,
                color: fc.readable(fc.brand),
              ),
            ),
          ),
          const SizedBox(height: KSpace.lg),
          Text(
            sh.reelsEnd,
            textAlign: TextAlign.center,
            style: FType.headline.copyWith(color: fc.text),
          ),
          const SizedBox(height: KSpace.xl),
          FilledButton.icon(
            onPressed: onStudy,
            icon: const Icon(Icons.menu_book_rounded),
            label: Text(sh.goStudy),
          ),
          if (onRestart != null) ...[
            const SizedBox(height: KSpace.sm),
            TextButton.icon(
              onPressed: onRestart,
              icon: const Icon(Icons.vertical_align_top_rounded),
              label: Text(sh.reelsStartAgain),
            ),
          ],
        ],
      ),
    );
  }
}
