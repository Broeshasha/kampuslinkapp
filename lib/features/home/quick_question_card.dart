import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:flutter/material.dart';
import '../../ui/fhemt/haptics.dart';

import '../../core/l10n/locale_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../../render/block_style.dart';
import '../../render/compact_figure.dart';
import '../../render/rich_block_text.dart';
import '../../data/learning/option_order.dart';
import 'post_backdrop.dart';

/// Feed post Q: one MCQ about something the student knows. One tap answers
/// it; the right option and the explanation show at once.
class QuickQuestionCard extends StatefulWidget {
  const QuickQuestionCard({
    super.key,
    required this.prompt,
    required this.options,
    required this.correctIndex,
    required this.explanation,
    required this.language,
    required this.moduleName,
    required this.accent,
    required this.onAnswered,
    this.onReport,
    this.figure,
    this.optionFigures = const [],
    this.fullBleed = false,
    this.endInset = 0,
    this.topInset = 0,
    this.bottomInset = 0,
    this.questionId,
    this.shuffleSeed = '',
    this.onChosen,
  });

  /// Brain V1 stage 2: the option index the student tapped (misconceptions).
  final ValueChanged<int>? onChosen;

  /// Options shown in a stable shuffled order per student (null = as is).
  final int? questionId;
  final String shuffleSeed;

  final String prompt;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final String language;
  final String moduleName;
  final Color accent;
  final ValueChanged<bool> onAnswered;
  final VoidCallback? onReport;

  /// Optional diagram under the prompt, and one per option (WP16 B).
  final Map<String, dynamic>? figure;
  final List<Map<String, dynamic>?> optionFigures;

  /// Home feed: edge to edge; [endInset] keeps content clear of the rail.
  final bool fullBleed;
  final double endInset;
  final double topInset;
  final double bottomInset;

  @override
  State<QuickQuestionCard> createState() => _QuickQuestionCardState();
}

class _QuickQuestionCardState extends State<QuickQuestionCard> {
  int? _answer;

  /// Shown slot -> original index, fixed while this question is on screen
  /// (a late sign-in must not move the options under the finger).
  late List<int> _order = _newOrder();

  List<int> _newOrder() => widget.questionId == null
      ? [for (var i = 0; i < widget.options.length; i++) i]
      : optionOrder(
          widget.questionId!,
          widget.shuffleSeed,
          widget.options.length,
          options: widget.options,
        );

  @override
  void didUpdateWidget(QuickQuestionCard old) {
    super.didUpdateWidget(old);
    if (old.questionId != widget.questionId || old.options.length != widget.options.length) {
      _order = _newOrder();
    }
  }

  void _pick(int i) {
    if (_answer != null) return;
    Haptics.selection();
    setState(() => _answer = i);
    widget.onChosen?.call(i);
    widget.onAnswered(i == widget.correctIndex);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kc = context.kc;
    final lang = supportedLanguageCodes.contains(widget.language)
        ? widget.language
        : fallbackLanguageCode;
    final style = BlockStyle(
      language: lang,
      scale: 1.1,
      kc: kc,
      labels: lookupAppLocalizations(Locale(lang)),
      base: Theme.of(context).textTheme.bodyLarge ?? const TextStyle(),
    );
    final answer = _answer;
    return Directionality(
      textDirection: style.direction,
      child: Padding(
        padding: widget.fullBleed
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(
                KSpace.md,
                KSpace.xs,
                KSpace.md,
                KSpace.md,
              ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.fullBleed ? null : kc.surface,
            borderRadius: widget.fullBleed
                ? BorderRadius.zero
                : BorderRadius.circular(KRadius.sheet),
            border: widget.fullBleed
                ? null
                : Border.all(color: widget.accent.withValues(alpha: 0.45)),
          ),
          child: Stack(
            children: [
              if (widget.fullBleed)
                Positioned.fill(child: PostBackdrop(accent: widget.accent)),
              SingleChildScrollView(
                padding: EdgeInsetsDirectional.fromSTEB(
                  KSpace.lg,
                  KSpace.lg + widget.topInset,
                  KSpace.lg + widget.endInset,
                  KSpace.lg + widget.bottomInset,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          color: widget.accent,
                          size: 18,
                        ),
                        const SizedBox(width: KSpace.xs),
                        Expanded(
                          child: Text(
                            '${l10n.roleQuiz.toUpperCase()} \u00b7 ${widget.moduleName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (widget.onReport != null)
                          IconButton(
                            tooltip: l10n.reportMistake,
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onReport,
                            icon: Icon(
                              Icons.flag_outlined,
                              color: kc.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: KSpace.md),
                    RichBlockText(
                      text: widget.prompt,
                      style: BlockStyle(
                        language: style.language,
                        scale: style.scale * 1.1,
                        kc: kc,
                        labels: style.labels,
                        base: style.base.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (widget.figure case final fig?) ...[
                      const SizedBox(height: KSpace.md),
                      CompactFigure(
                        figure: fig,
                        language: style.language,
                        height: 160,
                      ),
                    ],
                    const SizedBox(height: KSpace.md),
                    OptionGrid(
                      count: widget.options.length,
                      withFigures: widget.optionFigures.isNotEmpty,
                      itemBuilder: (context, slot) => _option(
                        context,
                        _order[slot],
                        answer,
                        style,
                      ),
                    ),
                    if (answer != null) ...[
                      Text(
                        answer == widget.correctIndex
                            ? l10n.quickRight
                            : l10n.quickWrong,
                        style: TextStyle(
                          color: answer == widget.correctIndex
                              ? kc.success
                              : kc.accentText,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (widget.explanation.isNotEmpty) ...[
                        const SizedBox(height: KSpace.xs),
                        RichBlockText(text: widget.explanation, style: style),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option(BuildContext context, int i, int? answer, BlockStyle style) {
    final kc = context.kc;
    final right = i == widget.correctIndex;
    final color = answer == null
        ? kc.border
        : right
        ? kc.success
        : i == answer
        ? context.fc.wrong
        : kc.border;
    return Material(
      key: ValueKey<String>('option-$i'),
      color: answer != null && (right || i == answer)
          ? color.withValues(alpha: 0.14)
          : kc.surface.withValues(alpha: widget.fullBleed ? 0.55 : 1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KRadius.button),
        side: BorderSide(color: color, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: answer == null ? () => _pick(i) : null,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.md),
          child: _optionBody(i, style),
        ),
      ),
    );
  }

  Widget _optionBody(int i, BlockStyle style) {
    final text = RichBlockText(text: widget.options[i], style: style);
    final fig = i < widget.optionFigures.length
        ? widget.optionFigures[i]
        : null;
    if (fig == null) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CompactFigure(
          figure: fig,
          language: style.language,
          height: 96,
          showCaption: false,
          zoomButton: true,
        ),
        const SizedBox(height: KSpace.xs),
        text,
      ],
    );
  }
}
