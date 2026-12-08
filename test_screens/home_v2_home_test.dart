// Founder screenshots of Home v2 part 2 (brief B + C + D): the new Home top /
// middle / bottom, a subject chip (tint change), 2-minute cards opened as
// Reels from the shelf; Arabic and French, 360x800 (+ text 1.3 for the top).
// SAMPLE data for the pictures (fixtures below: subject names, lesson
// titles, sample readiness, a sample unread channel, Night Battle from
// nb_fixtures, a Gold division). Real screens show only real data.
// The shelves go through the real code: buildLocalShelves + server shelves
// (fixtures) + mergeShelves + SimpleRulesRanker. No chapter art exists yet:
// every picture is the fallback tile.
//   flutter test test_screens/home_v2_home_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_home_v2/<screen>_<lang>.png
// (outside the repo's tracked files: pictures are never committed).

import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/shelves/channel_unread.dart';
import 'package:kampuslink/data/home/shelves/local_shelves.dart';
import 'package:kampuslink/data/home/shelves/shelf_merge.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/data/home/shelves/shelf_ranker.dart';
import 'package:kampuslink/data/profile/live_division.dart';
import 'package:kampuslink/data/profile/study_level.dart' show visibleModulesProvider;
import 'package:kampuslink/data/providers.dart' show appDatabaseProvider;
import 'package:kampuslink/data/reels/reels_source.dart';
import 'package:kampuslink/features/night_battle/nb_home_card.dart';
import 'package:kampuslink/features/profile/profile_page.dart' show DivisionCard;
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/models.dart' show HomeFeed;
import 'package:kampuslink/ui/fhemt/nav_bar.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

// ---------------------------------------------------------------- fixtures

const _subjects = {
  'ar': {3004: 'الرياضيات', 3002: 'العلوم الفيزيائية', 3001: 'علوم الطبيعة والحياة'},
  'fr': {3004: 'Mathématiques', 3002: 'Sciences physiques', 3001: 'Sciences de la nature'},
};

String _l(String lang, String ar, String fr) => lang == 'ar' ? ar : fr;

final _now = DateTime(2026, 12, 17, 16, 30);

/// The server part (kl-home v2 shelves, as the founder's config would send).
HomeFeed _serverFeed() => HomeFeed.fromJson({
  'v': 1,
  'shelves_v': 2,
  'shelves': [
    {
      'id': 'hero', 'type': 'hero', 'subject': 'physics',
      'data': {'subject': 'physics', 'chapter': '3002-ch2', 'minutes': 5},
    },
    {
      'id': 'fix_mistakes', 'type': 'list_rows', 'see_all': '/review',
      'data': {'play_all': '/review'},
      'items': [
        {'id': 'q:101', 'kind': 'question', 'subject': 'physics', 'route': '/question/101',
         'report': {'type': 'question', 'id': '101'},
         'title': {'ar': 'نصف العمر لنواة مشعّة', 'fr': 'Demi-vie d’un noyau radioactif'},
         'subtitle': {'ar': 'التحولات النووية', 'fr': 'Transformations nucléaires'}},
        {'id': 'q:102', 'kind': 'question', 'subject': 'maths', 'route': '/question/102',
         'report': {'type': 'question', 'id': '102'},
         'title': {'ar': 'نهاية دالة عند +∞', 'fr': 'Limite d’une fonction en +∞'},
         'subtitle': {'ar': 'النهايات والاستمرارية', 'fr': 'Limites et continuité'}},
        {'id': 'q:103', 'kind': 'question', 'subject': 'svt', 'route': '/question/103',
         'report': {'type': 'question', 'id': '103'},
         'title': {'ar': 'دور الريبوزوم في تركيب البروتين', 'fr': 'Rôle du ribosome'},
         'subtitle': {'ar': 'تركيب البروتين', 'fr': 'Synthèse des protéines'}},
      ],
    },
    {
      'id': 'bac_papers', 'type': 'bac_papers',
      'items': [
        {'id': 'p2025', 'kind': 'paper', 'route': '/modules/3002',
         'title': {'ar': 'بكالوريا 2025 - العلوم الفيزيائية', 'fr': 'Bac 2025 - Sciences physiques'}},
        {'id': 'p2024', 'kind': 'paper', 'route': '/modules/3004',
         'title': {'ar': 'بكالوريا 2024 - الرياضيات', 'fr': 'Bac 2024 - Mathématiques'}},
      ],
    },
    {
      'id': 'winter', 'type': 'seasonal',
      'kicker': {'ar': 'عطلة الشتاء', 'fr': 'Vacances d’hiver'},
      'title': {'ar': 'راجع الفصل الأول', 'fr': 'Révise le 1er trimestre'},
      'items': [
        {'id': 'w1', 'kind': 'lesson', 'subject': 'maths', 'route': '/modules/3004',
         'title': {'ar': 'الدوال الأسية', 'fr': 'Fonctions exponentielles'}},
      ],
    },
  ],
});

List<HomeShelfV2> _shelves(String lang, {HomeChip chip = HomeChip.forYou}) {
  final names = _subjects[lang]!;
  final s = HomeStrings(lang);
  final local = buildLocalShelves(
    LocalHomeInputs(
      bac: true,
      daily5Answered: 2,
      planSubject: FSubject.physics,
      planChapter: '3002-ch2',
      subjects: [
        for (final e in names.entries) HomeSubject(moduleId: e.key, name: e.value),
      ],
      resume: [
        HomeResume(
          id: 'resume',
          title: _l(lang, 'النهايات والاستمرارية', 'Limites et continuité'),
          subtitle: '${_l(lang, 'درس', 'Leçon')} · ${names[3004]}',
          route: 'app:resume',
          kind: ItemKind.lesson,
          subject: FSubject.maths,
        ),
      ],
      lastLevel: HomeResume(
        id: 'level',
        title: _l(lang, 'التحولات النووية', 'Transformations nucléaires'),
        subtitle: s.level(3),
        route: 'app:level',
        kind: ItemKind.level,
        subject: FSubject.physics,
        chapterId: '3002-ch2',
      ),
      botLevel: 12,
      worldMap: true,
      challenge: true,
      nbTonight: true,
      nbSubject: FSubject.physics,
      nbTime: '20:30',
      channels: [
        HomeChannel(id: 'se-maths', name: names[3004]!, subject: FSubject.maths),
        HomeChannel(id: 'se-physics', name: names[3002]!, subject: FSubject.physics),
      ],
      unread: {
        'se-maths': ChannelUnread(
          count: 3,
          lastAt: _now.subtract(const Duration(hours: 2)),
          lastPreview: _l(lang, 'سؤال اليوم: نهاية دالة كسرية', 'Question du jour : limite d’une fonction rationnelle'),
        ),
        'se-physics': ChannelUnread(
          count: 0,
          lastAt: _now.subtract(const Duration(days: 1)),
          lastPreview: _l(lang, 'درس اليوم: النشاط الإشعاعي', 'Leçon du jour : la radioactivité'),
        ),
      },
      readiness: [
        HomeReadiness(key: 'maths', name: names[3004]!, subject: FSubject.maths, value: 0.42),
        HomeReadiness(key: 'physics', name: names[3002]!, subject: FSubject.physics, value: 0.31),
        HomeReadiness(key: 'svt', name: names[3001]!, subject: FSubject.svt, value: 0.18),
      ],
      league: true,
    ),
    s,
  );
  return const SimpleRulesRanker().rank(
    mergeShelves(local, serverShelves(_serverFeed(), lang)),
    ShelfContext(
      now: _now,
      chip: chip,
      planSubject: FSubject.physics,
      nbSubject: FSubject.physics,
      unread: const {'channel:se-maths': 3},
    ),
  );
}

Widget _home(String lang, {HomeChip chip = HomeChip.forYou, ScrollController? controller}) {
  final names = _subjects[lang]!;
  return Scaffold(
    extendBody: true,
    body: HomeV2View(
      shelves: _shelves(lang, chip: chip),
      chips: homeChips(HomeStrings(lang), [
        for (final e in names.entries) (subjectForModule(e.key), e.value),
      ]),
      chip: chip,
      onChip: (_) {},
      tintSubject: chip.subject ?? FSubject.physics,
      now: _now,
      streak: 6,
      streakToday: 0.4,
      unreadTotal: 3,
      onBell: () {},
      avatarId: 4,
      controller: controller,
      actions: ShelfActions(
        onItem: (_) {},
        onMenu: (_) {},
        onRoute: (_) {},
        onHero: () {},
        onBonus: () {},
        reminderTime: '18:30',
        onReminder: () {},
      ),
      embeds: {
        'nb': NbHomeCardView(
          game: nbGame(subject: 'physics', bacNight: false),
          now: () => nbNow,
          onOpen: () {},
          onRemind: (_) {},
        ),
        'league': const DivisionCard(),
      },
    ),
    bottomNavigationBar: FhemtNavBar(
      tabs: defaultShellTabs,
      selectedIndex: 0,
      onSelected: (_) {},
    ),
  );
}

List<Reel> _reels(String lang) => [
  FlashReel(
    cardId: 1,
    moduleId: 3002,
    lessonId: 11,
    language: lang,
    front: _l(lang, 'ما هو نصف العمر t½؟', 'Qu’est-ce que la demi-vie t½ ?'),
    back: _l(
      lang,
      'المدة اللازمة لتفكك نصف عدد الأنوية الابتدائية.',
      'La durée au bout de laquelle la moitié des noyaux initiaux s’est désintégrée.',
    ),
  ),
];

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar', 'fr']) {
    final screens = <String, (Widget Function(), double?)>{
      'home_top': (() => _home(lang), null),
      'home_middle': (() => _home(lang, controller: ScrollController(initialScrollOffset: 900)), null),
      'home_bottom': (() => _home(lang, controller: ScrollController(initialScrollOffset: 99999)), -1),
      'home_chip_maths': (() => _home(lang, chip: HomeChip.subject(FSubject.maths)), null),
      'reels_from_shelf': (
        () => ReelsPage(scope: const ReelScope(moduleId: 3002)),
        null,
      ),
    };
    for (final scale in [1.0, 1.3]) {
      for (final e in screens.entries) {
        if (scale != 1.0 && e.key != 'home_top' && e.key != 'home_middle') continue;
        final name = scale == 1.0 ? e.key : '${e.key}_x13';
        testWidgets('$name $lang', (t) async {
          t.view.physicalSize = const Size(360, 800) * 2;
          t.view.devicePixelRatio = 2;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          // ignore: invalid_use_of_visible_for_testing_member
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();
          final db = AppDatabase(
            DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
          );
          addTearDown(db.close);
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                appDatabaseProvider.overrideWithValue(db),
                connectivityProvider.overrideWith((ref) => Stream.value(true)),
                phase2FlagsProvider.overrideWithValue(
                  const Phase2Flags(nightBattle: true, worldMap: true, challenge: true),
                ),
                liveDivisionProvider.overrideWith((ref) async => Division.gold),
                visibleModulesProvider.overrideWithValue(const AsyncData([])),
                scopedReelsProvider.overrideWith((ref, key) async => _reels(lang)),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: FhemtTheme.light(),
                locale: Locale(lang),
                supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                home: FhemtLook(forceReduceMotion: true, child: e.value.$1()),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 300));
          if (e.key == 'reels_from_shelf') {
            // the card's text is laid out after the deck loads
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
            await t.pump(const Duration(seconds: 1));
          }
          if (e.value.$2 == -1) {
            // the very bottom of the Home
            final sc = t.widget<CustomScrollView>(find.byType(CustomScrollView).first).controller!;
            sc.jumpTo(sc.position.maxScrollExtent);
            await t.pump(const Duration(milliseconds: 100));
          }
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
