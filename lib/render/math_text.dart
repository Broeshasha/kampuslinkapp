import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/theme/app_theme.dart';
import 'bare_math.dart';
import 'block_style.dart';
import 'code_block.dart';
import 'code_tokens.dart';
import 'bidi_math.dart';
import 'latex_plain.dart';
import 'math_view.dart';
import 'quran_text.dart';
import 'segments.dart';

/// Inline formulas longer than this (source chars) scroll sideways.
const _longInline = 60;

/// In one-line places (titles, list tiles) a formula longer than this is
/// shown as readable plain text instead of being drawn.
const _compactPlainAbove = 40;

/// Spans for a segmented text: highlights, inline math (LTR islands),
/// `inline code`. Shared by [MathText] and RichBlockText.
List<InlineSpan> buildMathSpans(
  List<TextSegment> segments, {
  required TextStyle base,
  required KampusColors kc,
  required bool rtl,
  bool shrinkMath = false,
  bool scrollMath = false,
  bool compact = false,
}) {
  String ltr(String t) => rtl ? '\u2066$t\u2069' : t;
  final iconSize = base.fontSize ?? 16;
  final spans = <InlineSpan>[];
  for (final s in segments) {
    if (s.verse) {
      final verse = quranStyle(base, compact: compact);
      spans.add(
        TextSpan(
          text: quranGlyphText(s.text),
          semanticsLabel: s.text,
          style: switch (s.kind) {
            SegmentKind.term => verse.copyWith(color: kc.accentText),
            SegmentKind.value => verse.copyWith(color: kc.xp),
            SegmentKind.warning => verse.copyWith(color: kc.warning),
            _ => verse,
          },
        ),
      );
      continue;
    }
    switch (s.kind) {
      case SegmentKind.plain:
        spans.addAll(plainTextSpans(fixBareCommands(s.text), rtl: rtl));
      case SegmentKind.term:
        spans.add(
          TextSpan(
            text: s.text,
            style: TextStyle(color: kc.accentText, fontWeight: FontWeight.w600),
          ),
        );
      case SegmentKind.value:
        spans.add(
          TextSpan(
            text: ltr(s.text),
            style: TextStyle(color: kc.xp, fontWeight: FontWeight.w700),
          ),
        );
      case SegmentKind.formula:
        spans.add(
          TextSpan(
            text: ltr(s.text),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              backgroundColor: kc.surfaceRaised,
            ),
          ),
        );
      case SegmentKind.warning:
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(
              Icons.warning_amber_rounded,
              size: iconSize,
              color: kc.warning,
            ),
          ),
        );
        spans.add(
          TextSpan(
            text: ' ${s.text}',
            style: TextStyle(color: kc.warning, fontWeight: FontWeight.w700),
          ),
        );
      case SegmentKind.code:
        spans.add(
          TextSpan(
            text: ltr(s.text),
            style: TextStyle(
              fontFamily: codeFontFamily,
              fontFamilyFallback: codeFontFallback,
              fontSize: (base.fontSize ?? 16) * 0.92,
              color: kc.accentText,
              backgroundColor: kc.surfaceRaised,
            ),
          ),
        );
      case SegmentKind.math:
        spans.add(
          _mathSpan(s.text, base, ltr, shrinkMath, compact, scrollMath),
        );
    }
  }
  return spans;
}

InlineSpan _mathSpan(
  String latex,
  TextStyle base,
  String Function(String) ltr,
  bool shrinkMath,
  bool compact, [
  bool scrollMath = false,
]) {
  final src = normalizeLatexEscapes(latex);
  if (compact) {
    if (src.length > _compactPlainAbove) {
      return TextSpan(text: ltr(mathToPlain(src)));
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: InlineMath(latex: src, style: base),
      ),
    );
  }
  if (shrinkMath) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: InlineMath(latex: src, style: base),
      ),
    );
  }
  // Narrow places (exams, practice): any formula may scroll sideways, so a
  // formula wider than the line never overflows (320 px phone, big text).
  if (scrollMath || src.length > _longInline) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      // LTR: in Arabic text the formula opens at its start (left), not
      // scrolled to its end.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: InlineMath(latex: src, style: base),
        ),
      ),
    );
  }
  // Short formulas sit on the text baseline as before; when one is still
  // wider than the line (small phone, big text), it scrolls sideways
  // instead of overflowing.
  return WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: InlineScroll(
      child: InlineMath(latex: src, style: base),
    ),
  );
}

/// [child] on one line that scrolls sideways when wider than the space,
/// and keeps the child's text baseline (a plain scroll view has none, so
/// the formula would sit too high in the sentence).
class InlineScroll extends StatefulWidget {
  const InlineScroll({super.key, required this.child});

  final Widget child;

  @override
  State<InlineScroll> createState() => _InlineScrollState();
}

class _InlineScrollState extends State<InlineScroll> {
  final _baseline = _BaselineBox();

  @override
  Widget build(BuildContext context) => Directionality(
    // A formula reads left to right: it opens at its start in Arabic too.
    textDirection: TextDirection.ltr,
    child: _BaselineReader(
      box: _baseline,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _BaselineWriter(box: _baseline, child: widget.child),
      ),
    ),
  );
}

class _BaselineBox {
  double? value;
}

/// Inside the scroll view: remembers the child's baseline at each layout.
class _BaselineWriter extends SingleChildRenderObjectWidget {
  const _BaselineWriter({required this.box, super.child});

  final _BaselineBox box;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBaselineWriter(box);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBaselineWriter renderObject,
  ) => renderObject.box = box;
}

class _RenderBaselineWriter extends RenderProxyBox {
  _RenderBaselineWriter(this.box);

  _BaselineBox box;

  @override
  void performLayout() {
    super.performLayout();
    box.value = child?.getDistanceToBaseline(
      TextBaseline.alphabetic,
      onlyReal: true,
    );
  }
}

/// Around the scroll view: reports the remembered baseline to the text.
class _BaselineReader extends SingleChildRenderObjectWidget {
  const _BaselineReader({required this.box, super.child});

  final _BaselineBox box;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBaselineReader(box);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBaselineReader renderObject,
  ) => renderObject.box = box;
}

class _RenderBaselineReader extends RenderProxyBox {
  _RenderBaselineReader(this.box);

  _BaselineBox box;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      box.value ?? super.computeDistanceToActualBaseline(baseline);
}

/// THE widget for any text that comes from content (titles, cards,
/// questions, captions, lists...). Draws \( \) / $ $ inline math, \[ \] /
/// $$ $$ display math, `inline code` and ```fences```. Math stays an LTR
/// island inside Arabic text. A formula that cannot be drawn shows as
/// small plain text (logged), never a red error.
///
/// With [maxLines] (titles, list tiles) everything stays on the given lines:
/// short formulas are drawn small, long ones become plain text, and the
/// text ends with an ellipsis.
///
/// A string without any math or code is drawn as a plain [Text], so it
/// costs nothing to use MathText everywhere.
class MathText extends StatelessWidget {
  const MathText(
    this.text, {
    super.key,
    this.style,
    this.highlights = const <Object?>[],
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.textDirection,
    this.softWrap,
    this.blockStyle,
    this.shrinkMath = false,
  });

  final String text;
  final TextStyle? style;
  final List<Object?> highlights;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final bool? softWrap;

  /// Lesson style: when given, ```fences``` are drawn with CodeBlock.
  final BlockStyle? blockStyle;

  /// Narrow places: formulas wider than the line are scaled down.
  final bool shrinkMath;

  bool get _compact => maxLines != null;

  TextOverflow? get _overflow =>
      overflow ?? (_compact ? TextOverflow.ellipsis : null);

  @override
  Widget build(BuildContext context) {
    final t = wrapBareMath(normalizeLatexEscapes(text));
    if (!mayContainMath(t) && highlights.isEmpty && !hasQuran(t)) {
      // RTL: the plain-text exceptions of bidi_math (e.g. a chemical
      // formula ending in a charge sign) apply here too.
      final rtlHere =
          (textDirection ?? Directionality.maybeOf(context)) ==
          TextDirection.rtl;
      return Text(
        rtlHere ? isolateMathRuns(t) : t,
        style: style,
        maxLines: maxLines,
        overflow: _overflow,
        textAlign: textAlign,
        textDirection: textDirection,
        softWrap: softWrap,
      );
    }
    final base = DefaultTextStyle.of(context).style.merge(style);
    final rtl =
        (textDirection ?? Directionality.maybeOf(context)) == TextDirection.rtl;
    final kc = context.kc;
    final Widget body = _compact
        ? _line(latexFreeFences(t), base, kc, rtl)
        : _blocks(context, t, base, kc, rtl);
    if (!t.contains(r'\') && !t.contains(r'$')) return body;
    return Semantics(
      label: latexToPlain(t),
      excludeSemantics: true,
      child: body,
    );
  }

  Widget _line(String t, TextStyle base, KampusColors kc, bool rtl) {
    return Text.rich(
      TextSpan(
        style: style,
        children: buildMathSpans(
          segmentText(t, highlights),
          base: base,
          kc: kc,
          rtl: rtl,
          compact: true,
        ),
      ),
      maxLines: maxLines,
      overflow: _overflow,
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
    );
  }

  Widget _paragraph(String t, TextStyle base, KampusColors kc, bool rtl) {
    return Text.rich(
      TextSpan(
        style: style,
        children: buildMathSpans(
          segmentText(t, highlights),
          base: base,
          kc: kc,
          rtl: rtl,
          shrinkMath: shrinkMath,
        ),
      ),
      overflow: overflow,
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
    );
  }

  Widget _blocks(
    BuildContext context,
    String t,
    TextStyle base,
    KampusColors kc,
    bool rtl,
  ) {
    final children = <Widget>[];
    for (final part in splitFences(t)) {
      if (part.code) {
        final bs = blockStyle;
        children.add(
          bs != null
              ? CodeBlock(code: part.text, language: part.language, style: bs)
              : _PlainCode(code: part.text, base: base, kc: kc),
        );
        continue;
      }
      for (final chunk in splitDisplayMath(part.text)) {
        children.add(
          chunk.display
              ? MathDisplay(latex: chunk.text, style: base)
              : _paragraph(chunk.text, base, kc, rtl),
        );
      }
    }
    if (children.length == 1) return children.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: children[i],
          ),
      ],
    );
  }
}

/// One-line places: code fences become their code text, display math
/// becomes inline math.
String latexFreeFences(String t) {
  if (!t.contains('```') && !t.contains(r'\[') && !t.contains(r'$$')) return t;
  final b = StringBuffer();
  for (final part in splitFences(t)) {
    if (b.isNotEmpty) b.write(' ');
    b.write(part.code ? '`${part.text.replaceAll('\n', ' ')}`' : part.text);
  }
  return b.toString().replaceAll('\n', ' ');
}

class _PlainCode extends StatelessWidget {
  const _PlainCode({required this.code, required this.base, required this.kc});

  final String code;
  final TextStyle base;
  final KampusColors kc;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: kc.surfaceRaised,
          borderRadius: BorderRadius.circular(8),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(
            code,
            style: base.copyWith(
              fontFamily: codeFontFamily,
              fontFamilyFallback: codeFontFallback,
              fontSize: (base.fontSize ?? 16) * 0.9,
            ),
          ),
        ),
      ),
    );
  }
}
