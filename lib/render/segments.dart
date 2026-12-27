/// CONTENT_FORMAT 5.3: split a text into plain / highlighted / inline-math
/// / inline-code segments. Inline math \( ... \) is cut out first, then
/// `inline code` (WP16 C); highlights are placed
/// longest first, first free occurrence, never overlapping; a highlight whose
/// text is not found is ignored.
library;

import 'latex_plain.dart';
import 'quran_text.dart';

enum SegmentKind { plain, term, value, formula, warning, math, code }

class TextSegment {
  const TextSegment(this.text, this.kind, {this.verse = false});

  final String text;
  final SegmentKind kind;

  /// Words of the Quran: drawn with the Quran font.
  final bool verse;

  @override
  bool operator ==(Object other) =>
      other is TextSegment &&
      other.text == text &&
      other.kind == kind &&
      other.verse == verse;

  @override
  int get hashCode => Object.hash(text, kind, verse);

  @override
  String toString() => '${verse ? 'verse ' : ''}${kind.name}($text)';
}

SegmentKind _kindOf(String? kind) => switch (kind) {
  'term' => SegmentKind.term,
  'value' => SegmentKind.value,
  'formula' => SegmentKind.formula,
  'warning' => SegmentKind.warning,
  _ => SegmentKind.plain,
};

final _inlineCode = RegExp(r'`([^`\n]+)`');

List<TextSegment> segmentText(String text, List<Object?> highlights) {
  final ranges = <({int start, int end, SegmentKind kind, String text})>[];
  // \( \), $ $, and (as a fallback when not split out first) \[ \] / $$ $$.
  for (final p in splitMath(text)) {
    if (!p.isMath) continue;
    ranges.add((
      start: p.start,
      end: p.end,
      kind: SegmentKind.math,
      text: p.text,
    ));
  }
  bool overlaps(int s, int e) => ranges.any((r) => s < r.end && e > r.start);
  for (final m in _inlineCode.allMatches(text)) {
    if (overlaps(m.start, m.end)) continue;
    ranges.add((
      start: m.start,
      end: m.end,
      kind: SegmentKind.code,
      text: m.group(1) ?? '',
    ));
  }
  final wanted = [
    for (final h in highlights)
      if (h is Map && h['text'] is String && (h['text'] as String).isNotEmpty)
        (text: h['text'] as String, kind: _kindOf(h['kind']?.toString())),
  ]..sort((a, b) => b.text.length.compareTo(a.text.length));
  for (final h in wanted) {
    var from = 0;
    while (true) {
      final i = text.indexOf(h.text, from);
      if (i < 0) break;
      final e = i + h.text.length;
      if (!overlaps(i, e)) {
        ranges.add((start: i, end: e, kind: h.kind, text: h.text));
        break;
      }
      from = i + 1;
    }
  }
  ranges.sort((a, b) => a.start.compareTo(b.start));
  final out = <TextSegment>[];
  final verses = quranRanges(text);
  // A piece of the source text, cut where verse words start and end.
  void add(int from, int to, SegmentKind kind) {
    var at = from;
    for (final v in verses) {
      if (v.end <= at || v.start >= to) continue;
      if (v.start > at) {
        out.add(TextSegment(text.substring(at, v.start), kind));
        at = v.start;
      }
      final end = v.end < to ? v.end : to;
      out.add(TextSegment(text.substring(at, end), kind, verse: true));
      at = end;
    }
    if (at < to) out.add(TextSegment(text.substring(at, to), kind));
  }

  var pos = 0;
  for (final r in ranges) {
    if (r.start > pos) add(pos, r.start, SegmentKind.plain);
    if (r.kind == SegmentKind.math || r.kind == SegmentKind.code) {
      out.add(TextSegment(r.text, r.kind));
    } else {
      add(r.start, r.end, r.kind);
    }
    pos = r.end;
  }
  if (pos < text.length) add(pos, text.length, SegmentKind.plain);
  return out;
}
