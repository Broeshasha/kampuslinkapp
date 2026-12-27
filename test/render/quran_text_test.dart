// Quran quotations: every sign is in the bundled font, only the verse words
// use it (docs/claude/QURAN_FONT.md).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/core/theme/font_licenses.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/block_style.dart';
import 'package:kampuslink/render/math_text.dart';
import 'package:kampuslink/render/quran_text.dart';
import 'package:kampuslink/render/rich_block_text.dart';
import 'package:kampuslink/render/segments.dart';

import '../helpers/pump_in_app.dart';

/// Code points of a TrueType font (cmap formats 4 and 12).
Set<int> fontCodePoints(File file) {
  final d = ByteData.sublistView(file.readAsBytesSync());
  final out = <int>{};
  for (var i = 0; i < d.getUint16(4); i++) {
    final rec = 12 + 16 * i;
    if (d.getUint32(rec) != 0x636D6170) continue; // 'cmap'
    final cmap = d.getUint32(rec + 8);
    for (var t = 0; t < d.getUint16(cmap + 2); t++) {
      final sub = cmap + d.getUint32(cmap + 4 + 8 * t + 4);
      final format = d.getUint16(sub);
      if (format == 12) {
        for (var g = 0; g < d.getUint32(sub + 12); g++) {
          final at = sub + 16 + 12 * g;
          final first = d.getUint32(at);
          final glyph = d.getUint32(at + 8);
          for (var c = first; c <= d.getUint32(at + 4); c++) {
            if (glyph + c - first != 0) out.add(c);
          }
        }
      } else if (format == 4) {
        final x2 = d.getUint16(sub + 6);
        for (var s = 0; s < x2; s += 2) {
          final end = d.getUint16(sub + 14 + s);
          final start = d.getUint16(sub + 16 + x2 + s);
          final delta = d.getUint16(sub + 16 + 2 * x2 + s);
          final rangeAt = sub + 16 + 3 * x2 + s;
          final range = d.getUint16(rangeAt);
          for (var c = start; c <= end && c != 0xFFFF; c++) {
            var g = c;
            if (range != 0) {
              g = d.getUint16(rangeAt + range + 2 * (c - start));
              if (g == 0) continue;
            }
            if ((g + delta) & 0xFFFF != 0) out.add(c);
          }
        }
      }
    }
  }
  return out;
}

/// (text, style) of every text run drawn.
List<(String, TextStyle)> _runs(WidgetTester tester) {
  final out = <(String, TextStyle)>[];
  void walk(InlineSpan s, TextStyle inherited) {
    if (s is! TextSpan) return;
    final style = inherited.merge(s.style);
    if (s.text != null) out.add((s.text!, style));
    for (final c in s.children ?? const <InlineSpan>[]) {
      walk(c, style);
    }
  }

  for (final r in tester.widgetList<RichText>(find.byType(RichText))) {
    walk(r.text, const TextStyle());
  }
  return out;
}

void main() {
  final fixture =
      jsonDecode(
            File('test_screens/fixtures/quran_verses.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final verses = [
    for (final v in fixture['verses'] as List)
      (v as Map<String, dynamic>)['text'] as String,
  ];
  Set<int> points(String key) => {
    for (final c in fixture[key] as List) int.parse(c as String, radix: 16),
  };
  final font = fontCodePoints(File('assets/fonts/ScheherazadeNew-Regular.ttf'));

  // One word of a verse, simplified signs (as in the module on 26 Dec).
  const word = '\u0623\u064E\u0646\u0651\u064E\u0649\u0670';

  group('font', () {
    test('has every code point of the verses', () {
      final module = points('code_points_module_3028');
      final whole = points('code_points_whole_warsh_text');
      expect(module, hasLength(64));
      expect(whole, hasLength(70));
      expect(whole.containsAll(module), isTrue);
      expect(whole.difference(font).map((c) => c.toRadixString(16)), isEmpty);
    });

    test('has every code point that is really drawn', () {
      for (final v in verses) {
        final missing = quranGlyphText(v).runes.toSet().difference(font);
        expect(missing, isEmpty, reason: v);
      }
    });

    test('the check can fail: Cairo does not have these signs', () {
      final cairo = fontCodePoints(File('assets/fonts/Cairo-Regular.ttf'));
      expect(cairo, contains(0x0628));
      expect(cairo, isNot(contains(0x0870)));
    });

    testWidgets('its licence is in the licences page', (tester) async {
      registerFontLicenses();
      final entry = await tester.runAsync(
        () => LicenseRegistry.licenses.firstWhere(
          (l) => l.packages.contains('ScheherazadeNew'),
        ),
      );
      expect(
        entry!.paragraphs.map((p) => p.text).join(' '),
        contains('SIL Global'),
      );
    });
  });

  group('what is a verse', () {
    test('every real verse is found whole', () {
      for (final v in verses) {
        expect(quranRanges('a {$v} b'), [(start: 3, end: 3 + v.length)]);
      }
    });

    test('verse numbers and braces stay out', () {
      const t = '{$word (101) $word (102)}';
      expect(
        [for (final r in quranRanges(t)) t.substring(r.start, r.end)],
        [word, word],
      );
    });

    test('sets, formulas and plain Arabic between braces are not verses', () {
      for (final t in [
        '{1, 2, 3}',
        '{\u0623\u060C \u0628}',
        '{\u0623 \u0628}',
        '{\u0627\u0644\u0639\u0644\u0645}',
        r'\(\frac{a}{b}\)',
        word,
        '{$word',
        '{}',
      ]) {
        expect(hasQuran(t), isFalse, reason: t);
      }
    });

    test('a highlight inside a verse keeps its colour and the font', () {
      final s = segmentText('x {$word $word} y', [
        {'text': '$word}', 'kind': 'term'},
      ]);
      expect(s, const [
        TextSegment('x {', SegmentKind.plain),
        TextSegment('$word ', SegmentKind.plain, verse: true),
        TextSegment(word, SegmentKind.term, verse: true),
        TextSegment('}', SegmentKind.term),
        TextSegment(' y', SegmentKind.plain),
      ]);
    });
  });

  test('the five spellings of the King Fahd font', () {
    expect(quranGlyphText('\u0651\u0650\u06D1\u0646'), '\u0651\u0650\u064A\u0646');
    expect(
      quranGlyphText('\u0627\u0670\u0645 \u0627\u0670\u0645'),
      '\u0640\u200C\u0627\u0645 \u0640\u200C\u0627\u0645',
    );
    // inside a word the small alef stays
    expect(quranGlyphText('\u0648\u0627\u0670'), '\u0648\u0627\u0670');
    expect(
      quranGlyphText('\u0644\u064E\u0623\u0653\u0645'),
      '\u0644\u064E\u0640\u0654\u064E\u0627\u0645',
    );
    expect(quranGlyphText('\u0626\u0650'), '\u0649\u0655\u0650');
    expect(quranGlyphText('\u0621\u0650\u06E2'), '\u0621\u0650\u06ED');
    expect(quranGlyphText('\u0621\u064E\u06E2'), '\u0621\u064E\u06E2');
    expect(quranGlyphText(word), word);
  });

  group('widgets', () {
    void check(WidgetTester tester, String verse) {
      final runs = _runs(tester);
      final drawn = runs.where((r) => r.$2.fontFamily == quranFontFamily);
      expect(drawn.map((r) => r.$1), [quranGlyphText(verse)]);
      expect(drawn.single.$2.fontWeight, FontWeight.w400);
      expect(drawn.single.$2.fontSize, 16 * quranFontScale);
      final rest = runs.where((r) => r.$2.fontFamily != quranFontFamily);
      expect(rest.map((r) => r.$1).join('|'), 'Said {|} [2]');
      expect(rest.map((r) => r.$2.fontFamily).toSet(), {'Cairo'});
    }

    testWidgets('MathText: the font only on the verse', (tester) async {
      await pumpInApp(
        tester,
        MathText(
          'Said {${verses.first}} [2]',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      );
      check(tester, verses.first);
    });

    testWidgets('RichBlockText (lesson, card, quiz, exam)', (tester) async {
      await pumpInApp(
        tester,
        Builder(
          builder: (context) => RichBlockText(
            text: 'Said {${verses.first}} [2]',
            style: BlockStyle(
              language: 'ar',
              scale: 1,
              kc: context.kc,
              labels: AppLocalizations.of(context),
              base: Theme.of(context).textTheme.bodyLarge!,
            ),
          ),
        ),
      );
      check(tester, verses.first);
    });

    testWidgets('other texts: still one plain Text, no new font', (
      tester,
    ) async {
      for (final t in ['The set {1, 2}', word, 'A {\u0623\u060C \u0628} b']) {
        await pumpInApp(tester, MathText(t));
        expect(find.text(t), findsOneWidget);
        expect(
          _runs(tester).where((r) => r.$2.fontFamily == quranFontFamily),
          isEmpty,
        );
      }
    });

    testWidgets('320 px, text twice as big: no overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpInApp(
        tester,
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(
              children: [for (final v in verses.take(3)) MathText('{$v}')],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
