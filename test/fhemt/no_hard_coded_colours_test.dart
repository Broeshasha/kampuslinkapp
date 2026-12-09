// Colour pass (founder 9 Dec): every colour comes from the tokens. Colour
// codes live ONLY in lib/core/theme/palette.dart; widgets read context.fc /
// context.kc (or FPalette for fixed art). This test fails when a new
// `Color(0x...)`, `Color.fromARGB/fromRGBO(...)` or `Colors.<name>` appears
// anywhere else in lib/. `Colors.transparent` is allowed (it is no colour).
// docs/claude/COLOURS.md lists the tokens.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files allowed to hold colour literals, and why.
const allowList = {
  // the palette itself: the one place with colour codes
  'lib/core/theme/palette.dart',
  // Kampus Store (CLAUDE.md rule 2: never touched): a shop theme's hex
  // colour from the server, and its swatch label
  'lib/data/shop/shop_models.dart',
  'lib/features/shop/shop_page.dart',
};

final _literal = RegExp(
  r'(^|[^A-Za-z0-9_])(Color\(\s*0x|Color\.from(ARGB|RGBO)\(|Colors\.(?!transparent\b)[a-z])',
);

void main() {
  test('no hard-coded colours in lib/ outside the palette', () {
    final found = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final path = f.path.replaceAll('\\', '/');
      if (allowList.contains(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final code = line.split('//').first; // comments may name colours
        if (_literal.hasMatch(code)) found.add('$path:${i + 1}: ${line.trim()}');
      }
    }
    expect(
      found,
      isEmpty,
      reason:
          'Use a token (context.fc / context.kc / FPalette in '
          'lib/core/theme/palette.dart) instead of:\n${found.join('\n')}',
    );
  });

  test('the allow-list only names files that exist', () {
    for (final p in allowList) {
      expect(File(p).existsSync(), isTrue, reason: p);
    }
  });
}
