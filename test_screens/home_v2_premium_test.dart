// Founder screenshots of Home v2 part 3 (premium feel, brief E): the
// illustrated empty / error states (Home offline + error, Play "soon",
// Reels empty, channels none joined), Home while pulling to refresh (the
// ف mark), and the "Done for today" confetti frame. Arabic and French,
// 360x800 (+ text 1.3 for the states). SAMPLE data for the pictures.
//   flutter test test_screens/home_v2_premium_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_home_v2/<screen>_<lang>.png
// (outside the repo's tracked files: pictures are never committed).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/features/play/play_page.dart' show PlayView;
import 'package:kampuslink/features/reels/reels_page.dart' show ReelsEmpty;
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart' show FLoad;
import 'package:kampuslink/ui/fhemt/empty_state.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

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

String _l(String lang, String ar, String fr) => lang == 'ar' ? ar : fr;

List<HomeShelfV2> _shelves(String lang, {bool done = false}) => [
  HomeShelfV2(
    id: 'hero',
    kind: ShelfKind.hero,
    subject: FSubject.physics,
    data: {
      'title': _l(lang, '5 أسئلة بمستوى البكالوريا', '5 questions niveau bac'),
      'minutes': 5,
      'steps_done': done ? 5 : 2,
      'steps_total': 5,
      'done': done,
      'nb_time': done ? '20:30' : null,
    },
  ),
  HomeShelfV2(
    id: 'quick_picks',
    kind: ShelfKind.quickPicks,
    items: [
      for (final (i, s) in [
        FSubject.maths,
        FSubject.physics,
        FSubject.svt,
        FSubject.chemistry,
        FSubject.philosophy,
        FSubject.english,
      ].indexed)
        ShelfItem(
          id: 'qp:$i',
          title: _l(lang, 'مراجعة سريعة ${i + 1}', 'Révision rapide ${i + 1}'),
          subtitle: _l(lang, '5 دقائق', '5 min'),
          subject: s,
          kind: ItemKind.review,
          route: '/review',
        ),
    ],
  ),
];

Widget _home(
  String lang, {
  List<HomeShelfV2>? shelves,
  FLoad load = FLoad.ready,
  bool celebrate = false,
}) => HomeV2View(
  shelves: shelves ?? _shelves(lang),
  chips: homeChips(HomeStrings(lang), [
    (FSubject.maths, _l(lang, 'الرياضيات', 'Maths')),
    (FSubject.physics, _l(lang, 'الفيزياء', 'Physique')),
  ]),
  chip: HomeChip.forYou,
  onChip: (_) {},
  actions: ShelfActions(
    onItem: (_) {},
    onMenu: (_) {},
    onRoute: (_) {},
    onHero: () {},
    onBonus: () {},
  ),
  now: DateTime(2026, 12, 17, 16, 30),
  tintSubject: FSubject.physics,
  load: load,
  onRetry: () {},
  savedAt: DateTime(2026, 12, 17, 14, 20),
  streak: 12,
  streakToday: 1,
  streakDone: true,
  celebrate: celebrate,
  onRefresh: () => Future<void>.delayed(const Duration(seconds: 30)),
);

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    // name -> (screen, reduce motion, what to do before the picture)
    final screens = <String, (Widget Function(), bool, Future<void> Function(WidgetTester)?)>{
      'state_home_offline': (
        () => _home(lang, shelves: const [], load: FLoad.offline),
        true,
        null,
      ),
      'state_home_error': (
        () => _home(lang, shelves: const [], load: FLoad.error),
        true,
        null,
      ),
      'state_play_soon': (() => PlayView(onStudy: () {}), true, null),
      'state_reels_empty': (() => const ReelsEmpty(), true, null),
      'state_channels_none': (
        () => Builder(
          builder: (context) => Center(
            child: FhemtEmptyState(
              art: EmptyArt.channels,
              title: FhemtStrings.of(context).emptyChannels,
              compact: true,
            ),
          ),
        ),
        true,
        null,
      ),
      // the ف mark half-way down (finger still on the screen)
      'home_pull_refresh': (
        () => _home(lang),
        false,
        (t) async {
          final g = await t.startGesture(const Offset(180, 300));
          for (var i = 0; i < 14; i++) {
            await g.moveBy(const Offset(0, 20));
            await t.pump(const Duration(milliseconds: 16));
          }
        },
      ),
      // "Done for today": the confetti 0.5 s in
      'home_done_confetti': (
        () => _home(lang, shelves: _shelves(lang, done: true), celebrate: true),
        false,
        (t) async => t.pump(const Duration(milliseconds: 500)),
      ),
    };
    for (final scale in [1.0, 1.3]) {
      for (final e in screens.entries) {
        if (scale != 1.0 && !e.key.startsWith('state_')) continue;
        final name = scale == 1.0 ? e.key : '${e.key}_x13';
        testWidgets('$name $lang', (t) async {
          t.view.physicalSize = const Size(360, 800) * 2;
          t.view.devicePixelRatio = 2;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final (build, reduce, before) = e.value;
          await t.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: FhemtTheme.light(),
              locale: Locale(lang),
              supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: FhemtLook(
                forceReduceMotion: reduce,
                child: Scaffold(body: build()),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 600));
          if (before != null) await before(t);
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
