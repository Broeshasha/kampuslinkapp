// Founder screenshots of Home v2 part 1 (brief A + resume bar of B): the Play
// tab with the Play pill active and the resume bar above it, Arabic and French,
// 360x800. SAMPLE data for the pictures (subject names, bot level, tonight's
// Night Battle from nb_fixtures, a Gold division); the app shows only real data.
//   flutter test test_screens/home_v2_play_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_home_v2/<screen>_<lang>.png
// (outside the repo's tracked files: pictures are never committed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/profile/live_division.dart';
import 'package:kampuslink/data/resume/resume_store.dart';
import 'package:kampuslink/features/night_battle/nb_home_card.dart';
import 'package:kampuslink/features/play/play_page.dart';
import 'package:kampuslink/features/play/resume_bar.dart';
import 'package:kampuslink/features/profile/profile_page.dart'
    show DivisionCard;
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

import 'nb_fixtures.dart';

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

const _names = {
  'ar': {3004: 'الرياضيات', 3002: 'العلوم الفيزيائية', 3001: 'علوم الطبيعة والحياة'},
  'fr': {3004: 'Mathématiques', 3002: 'Sciences physiques', 3001: 'Sciences de la nature et de la vie'},
};

Widget _bottom(int selected, ResumeItem item, String subject) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    ResumeBarView(
      item: item,
      subjectName: subject,
      onOpen: () {},
      onDismiss: () {},
    ),
    FhemtNavBar(
      tabs: defaultShellTabs,
      selectedIndex: selected,
      onSelected: (_) {},
    ),
  ],
);

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    final names = _names[lang]!;
    final screens = <String, Widget Function()>{
      // the Play tab, Play active (amber pill), a lesson to resume
      'play_tab': () => Scaffold(
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: PlayView(
            nightBattle: NbHomeCardView(
              game: nbGame(subject: 'physics', bacNight: false),
              now: () => nbNow,
              onOpen: () {},
              onRemind: (_) {},
            ),
            quickMatch: QuickMatch(
              botLevel: 12,
              moduleId: 3004,
              subjectName: names[3004]!,
              onPlay: () {},
            ),
            subjects: [
              for (final e in names.entries)
                PlaySubject(moduleId: e.key, name: e.value),
            ],
            onSubject: (_) {},
            onChallenge: () {},
            league: const DivisionCard(),
          ),
        ),
        bottomNavigationBar: _bottom(
          3, // Play (Nav V2: Home · Study · Reels · Play)
          ResumeItem(
            kind: ResumeKind.lesson,
            moduleId: 3004,
            lessonId: 1,
            title: lang == 'ar' ? 'النهايات والاستمرارية' : 'Limites et continuité',
            at: DateTime(2026, 12, 8),
          ),
          names[3004]!,
        ),
      ),
      // the resume bar on Home (a game to resume), Home active
      'resume_bar_home': () => Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: _bottom(
          0,
          ResumeItem(
            kind: ResumeKind.game,
            moduleId: 3002,
            chapterRef: 'ch2',
            level: 3,
            title: lang == 'ar' ? 'التحولات النووية' : 'Transformations nucléaires',
            at: DateTime(2026, 12, 8),
          ),
          names[3002]!,
        ),
      ),
      // cards to resume, Study active
      'resume_bar_cards': () => Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: _bottom(
          1,
          ResumeItem(
            kind: ResumeKind.cards,
            moduleId: 0,
            index: 4,
            at: DateTime(2026, 12, 8),
          ),
          '',
        ),
      ),
    };
    for (final scale in [1.0, 1.3]) {
      for (final e in screens.entries) {
        final name = scale == 1.0 ? e.key : '${e.key}_x13';
        testWidgets('$name $lang', (t) async {
          t.view.physicalSize = const Size(360, 800) * 2;
          t.view.devicePixelRatio = 2;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                phase2FlagsProvider.overrideWithValue(
                  const Phase2Flags(nightBattle: true),
                ),
                liveDivisionProvider.overrideWith((ref) async => Division.gold),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: FhemtTheme.light(),
                locale: Locale(lang),
                supportedLocales: const [
                  Locale('ar'),
                  Locale('fr'),
                  Locale('en'),
                ],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                home: FhemtLook(forceReduceMotion: true, child: e.value()),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 300));
          // nothing cut at text 1.0 and 1.3
          expect(t.takeException(), isNull);
          if (autoUpdateGoldenFiles) {
            Directory(_out).createSync(recursive: true);
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile(Uri.file('$_out/${name}_$lang.png')),
            );
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 3));
        });
      }
    }
  }
}
