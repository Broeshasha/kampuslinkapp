// Founder screenshots of the games screens (Arabic + French, 360x780),
// real reviewed SVT items (test_screens/fixtures/games_svt_ch2.json).
//   flutter test test_screens/games_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens/games_<screen>_<lang>.png
// (outside the repo's tracked files: docs/claude is never committed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

import 'games_fixtures.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', ['assets/fonts/Cairo-Regular.ttf', 'assets/fonts/Cairo-SemiBold.ttf', 'assets/fonts/Cairo-Bold.ttf']);
  await _font('NotoSans', ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf']);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

const _out = 'C:/kampuslink/docs/claude/screens';

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    for (final e in gamesScreens.entries) {
      testWidgets('${e.key} $lang', (t) async {
        t.view.physicalSize = const Size(360, 780) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: FhemtTheme.light(),
          locale: Locale(lang),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: e.value(lang))),
        ));
        await t.pump(const Duration(milliseconds: 300));
        if (e.key == 'games_classic_answered') {
          // show the feedback of a wrong answer
          final tiles = find.byType(InkWell);
          await t.tap(tiles.at(2));
          await t.pump(const Duration(milliseconds: 300));
        }
        if (autoUpdateGoldenFiles && Directory(_out).existsSync()) {
          await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/${e.key}_$lang.png')));
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      });
    }
  }
}
