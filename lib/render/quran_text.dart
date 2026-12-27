/// Quran quotations inside content texts (docs/claude/QURAN_FONT.md).
///
/// The Islamic sciences module writes every quotation between braces, with
/// the verse number in round brackets: `{words of the verse (255)}`. Those
/// words, and nothing else, are drawn with a Quran font. The text itself is
/// never changed: [quranGlyphText] is only what is handed to the font.
library;

import 'package:flutter/painting.dart';

/// Scheherazade New (SIL, OFL): has every sign of the King Fahd Complex
/// Warsh text. Licence: assets/fonts/OFL-ScheherazadeNew.txt.
const quranFontFamily = 'ScheherazadeNew';

/// The font draws small for its size: verses are set a little bigger.
const quranFontScale = 1.25;

/// Measured on every word of the module: the highest sign reaches 1.57 em
/// above the line, the lowest 0.87 em below.
const quranLineHeight = 2.4;

/// One-line places (titles, list tiles): the font's own line, less growth.
const quranCompactScale = 1.1;

final _braces = RegExp(r'\{([^{}]*)\}');
final _allowed = RegExp(
  '^(?:[\u0621-\u0655\u065C\u0670\u0671\u06D1\u06D2\u06E2\u06E5\u06E6\u06EC'
  '\u0870-\u0888\u08C9\u08CC\u08F0-\u08F2 \\n]|\\([0-9]+\\))+\$',
);
final _letter = RegExp('[\u0621-\u063F\u0641-\u064A\u0671\u06D2\u0870-\u0879]');
final _vowel = RegExp('[\u064B-\u0652\u0670]');
final _number = RegExp(r'\s*\([0-9]+\)\s*');

/// Between braces, only signs of the Quran text and verse numbers, and fully
/// vowelled: a set like {أ، ب} or a plain Arabic word is not a quotation.
bool _isVerse(String body) {
  if (!_allowed.hasMatch(body)) return false;
  final letters = _letter.allMatches(body).length;
  return letters > 0 && _vowel.allMatches(body).length * 2 >= letters;
}

/// Places of the verse words in [text]; braces and verse numbers stay out.
List<({int start, int end})> quranRanges(String text) {
  if (!text.contains('{')) return const [];
  final out = <({int start, int end})>[];
  for (final m in _braces.allMatches(text)) {
    final body = m.group(1)!;
    if (!_isVerse(body)) continue;
    final from = m.start + 1;
    var at = 0;
    for (final n in _number.allMatches(body)) {
      if (n.start > at) out.add((start: from + at, end: from + n.start));
      at = n.end;
    }
    if (at < body.length) out.add((start: from + at, end: from + body.length));
  }
  return out;
}

bool hasQuran(String text) => quranRanges(text).isNotEmpty;

const _marks =
    '[\u064B-\u0655\u065C\u0670\u06E2\u06E5\u06E6\u06EC\u08CC\u08F0-\u08F2]';
final _movedHamza = RegExp(
  '(?<![\u0621-\u06D3\u0870-\u0888])\u0627\u0670',
);
final _lamHamzaAlef = RegExp('\u0644($_marks*)\u0623\u0653');
final _hamzaKasra = RegExp('\u0626(\u0651?)\u0650');

/// The King Fahd text is written for its own font, which draws five
/// spellings in another way than Unicode says. Here they get the standard
/// spelling, so that this font shows the same signs as the printed text:
/// - U+06D1: a yeh with two dots (Unicode: three dots);
/// - alef + small alef at the start of a word: a stroke, then the alef;
/// - lam + alef-hamza + maddah: lam, hamza with fatha, alef (no maddah);
/// - yeh-hamza with kasra: the hamza stands under the line;
/// - kasra + small meem: the meem stands under the line.
String quranGlyphText(String verse) => verse
    .replaceAll('\u06D1', '\u064A')
    .replaceAll(_movedHamza, '\u0640\u200C\u0627')
    .replaceAllMapped(
      _lamHamzaAlef,
      (m) => '\u0644${m[1]}\u0640\u0654\u064E\u0627',
    )
    .replaceAllMapped(_hamzaKasra, (m) => '\u0649\u0655${m[1]}\u0650')
    .replaceAll('\u0650\u06E2', '\u0650\u06ED');

/// Style of verse words inside a text of [base] size. Always the normal
/// weight: a made-up bold would close the small signs.
TextStyle quranStyle(TextStyle base, {bool compact = false}) {
  final size = base.fontSize ?? 16;
  return TextStyle(
    fontFamily: quranFontFamily,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
    letterSpacing: 0,
    fontSize: size * (compact ? quranCompactScale : quranFontScale),
    height: compact ? null : quranLineHeight,
  );
}
