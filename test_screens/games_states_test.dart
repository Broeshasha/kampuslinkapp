// Founder screenshots of the Play tab of a subject while its lessons are
// downloading (calm line + progress, not «coming soon») and when its game
// files failed (line + Retry). Arabic and French, 360x800. SAMPLE progress.
//   flutter test test_screens/games_states_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_home_v2/games_<state>_<lang>.png
// (outside the repo's tracked files: pictures are never committed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/games/games_pages.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ]);
  await _font('NotoSans', [
    'assets/fonts/NotoSans-Regular.ttf',
    'assets/fonts/NotoSans-Bold.ttf',
  ]);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
}

const _out = 'C:/kampuslink/docs/claude/screens_home_v2';

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    final g = GamesStrings(lang);
    final title = lang == 'ar' ? 'العلوم الفيزيائية' : 'Sciences physiques';
    final screens = <String, Widget>{
      'games_downloading': GamesDownloading(
        moduleId: 3002,
        text: g.lessonsDownloading,
        progress: (done: 9, total: 23),
      ),
      'games_failed': GamesNote(text: g.gamesFailed, onRetry: () {}),
    };
    for (final e in screens.entries) {
      testWidgets('${e.key} $lang', (t) async {
        t.view.physicalSize = const Size(360, 800) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: FhemtTheme.light(),
            locale: Locale(lang),
            supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: FhemtLook(
              forceReduceMotion: true,
              child: FhemtFrame(
                child: Scaffold(
                  appBar: AppBar(title: Text(title)),
                  body: e.value,
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
        if (autoUpdateGoldenFiles) {
          Directory(_out).createSync(recursive: true);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(Uri.file('$_out/${e.key}_$lang.png')),
          );
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }
}
