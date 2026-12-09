// Home v2 part 2 widgets: the drawn Home (hero, chips, shelves, empty shelves
// hidden, skeleton), the ⋯ menu, the art fallback, cache-first loading.
// Test data only.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/home/shelves/shelf_merge.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/data/home/shelves/shelf_ranker.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart' show FLoad;
import 'package:kampuslink/ui/fhemt/home/v2/chapter_art.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/item_menu.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget child, {String lang = 'en'}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: child)),
);

const question = ShelfItem(
  id: 'q:12',
  title: 'Limits at infinity',
  subtitle: 'Maths',
  subject: FSubject.maths,
  kind: ItemKind.question,
  route: '/question/12',
  report: ReportTarget('question', '12'),
);

final shelves = [
  const HomeShelfV2(
    id: 'hero',
    kind: ShelfKind.hero,
    subject: FSubject.physics,
    data: {'title': '5 bac-level questions', 'minutes': 5, 'steps_done': 2, 'steps_total': 5, 'route': '/daily5'},
  ),
  const HomeShelfV2(
    id: 'quick_picks',
    kind: ShelfKind.quickPicks,
    items: [
      question,
      ShelfItem(id: 'qp:cards', title: 'Today’s cards', route: '/reels', kind: ItemKind.cards, minutes: 2),
      ShelfItem(id: 'qp:review', title: 'Review set', route: '/review', kind: ItemKind.review),
    ],
  ),
  const HomeShelfV2(
    id: 'fix',
    kind: ShelfKind.listRows,
    seeAll: '/review',
    data: {'play_all': '/review'},
    items: [question],
  ),
  // nothing real in it: never drawn
  const HomeShelfV2(id: 'ready', kind: ShelfKind.readyToLearn),
];

void tall(WidgetTester t) {
  t.view.physicalSize = const Size(400, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  ShelfActions actions({
    List<ShelfItem>? opened,
    List<ShelfItem>? menus,
    List<String>? routes,
    VoidCallback? onHero,
  }) => ShelfActions(
    onItem: (i) => opened?.add(i),
    onMenu: (i) => menus?.add(i),
    onRoute: (r) => routes?.add(r),
    onHero: onHero ?? () {},
  );

  Widget view({
    List<HomeShelfV2>? list,
    HomeChip chip = HomeChip.forYou,
    ValueChanged<HomeChip>? onChip,
    ShelfActions? a,
    FLoad load = FLoad.ready,
    String lang = 'en',
  }) {
    final ranked = const SimpleRulesRanker().rank(
      list ?? shelves,
      ShelfContext(now: DateTime(2026, 12, 15, 12), chip: chip),
    );
    return HomeV2View(
      shelves: ranked,
      chips: homeChips(HomeStrings(lang), const [(FSubject.maths, 'Maths'), (FSubject.physics, 'Physics')]),
      chip: chip,
      onChip: onChip ?? (_) {},
      actions: a ?? actions(),
      now: DateTime(2026, 12, 15, 12),
      tintSubject: FSubject.physics,
      load: load,
    );
  }

  testWidgets('Home draws hero, chips and real shelves; empty shelves hidden; See all / Play all', (t) async {
    final routes = <String>[];
    final opened = <ShelfItem>[];
    var hero = 0;
    final chips = <HomeChip>[];
    tall(t);
    await t.pumpWidget(app(view(
      a: actions(routes: routes, opened: opened, onHero: () => hero++),
      onChip: chips.add,
    )));
    expect(find.byKey(const ValueKey('home-tint')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-hero')), findsOneWidget);
    expect(find.text('Step 3 of 5'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf-quick_picks')), findsOneWidget);
    expect(find.byKey(const ValueKey('shelf-ready')), findsNothing);
    await t.tap(find.byKey(const ValueKey('hero-continue')));
    expect(hero, 1);
    await t.tap(find.byKey(const ValueKey('chip-subject:maths')));
    expect(chips.single, HomeChip.subject(FSubject.maths));
    await t.tap(find.byKey(const ValueKey('see-all-fix')));
    await t.tap(find.byKey(const ValueKey('play-all-fix')));
    expect(routes, ['/review', '/review']);
    await t.tap(find.byKey(const ValueKey('item-qp:cards')));
    expect(opened.single.route, '/reels');
  });

  testWidgets('chip filter on screen: physics hides maths items and shelves', (t) async {
    tall(t);
    await t.pumpWidget(app(view(chip: HomeChip.subject(FSubject.physics))));
    expect(find.byKey(const ValueKey('home-hero')), findsOneWidget);
    expect(find.byKey(const ValueKey('item-q:12')), findsNothing);
    expect(find.byKey(const ValueKey('shelf-fix')), findsNothing);
  });

  testWidgets('loading with nothing yet: skeleton shimmer, no spinner', (t) async {
    await t.pumpWidget(app(view(list: const [], load: FLoad.loading)));
    expect(find.byKey(const ValueKey('home-skeleton')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  for (final lang in ['ar', 'fr']) {
    testWidgets('text 1.3 at 360x800 never cut, 48 dp targets ($lang)', (t) async {
      t.view.physicalSize = const Size(360, 800) * 2;
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(app(view(lang: lang), lang: lang));
      expect(t.takeException(), isNull);
      final more = t.getSize(find.byKey(const ValueKey('more-q:12')).first);
      expect(more.width, greaterThanOrEqualTo(48));
      expect(t.getSize(find.byKey(const ValueKey('chip-for_you'))).height, greaterThanOrEqualTo(48));
      if (lang == 'ar') {
        // RTL: the first quick pick starts on the right
        final first = t.getTopLeft(find.byKey(const ValueKey('item-q:12')));
        final second = t.getTopLeft(find.byKey(const ValueKey('item-qp:cards')));
        expect(first.dx, greaterThan(second.dx));
      }
    });
  }

  group('⋯ menu', () {
    test('actions: report only with a target, challenge only for questions / levels with the switch on', () {
      expect(itemMenuActions(question, challengeOn: true), [
        ItemMenuAction.save, ItemMenuAction.notNow, ItemMenuAction.report, ItemMenuAction.challenge,
      ]);
      expect(itemMenuActions(question, challengeOn: false), [
        ItemMenuAction.save, ItemMenuAction.notNow, ItemMenuAction.report,
      ]);
      const cards = ShelfItem(id: 'c', title: 'c', kind: ItemKind.cards);
      expect(itemMenuActions(cards, challengeOn: true), [ItemMenuAction.save, ItemMenuAction.notNow]);
    });

    testWidgets('⋯ opens the sheet; the picked action comes back', (t) async {
      final picked = <ItemMenuAction?>[];
      tall(t);
      late BuildContext ctx;
      await t.pumpWidget(app(Builder(builder: (c) {
        ctx = c;
        return view(a: ShelfActions(
          onItem: (_) {},
          onRoute: (_) {},
          onMenu: (i) async => picked.add(await showItemMenu(ctx, i, challengeOn: true, saved: true)),
        ));
      })));
      await t.tap(find.byKey(const ValueKey('more-q:12')).first);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('item-menu-save')), findsOneWidget);
      expect(find.text('Remove from saved'), findsOneWidget);
      expect(find.byKey(const ValueKey('item-menu-report')), findsOneWidget);
      expect(find.byKey(const ValueKey('item-menu-challenge')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('item-menu-notNow')));
      await t.pumpAndSettle();
      expect(picked, [ItemMenuAction.notNow]);
    });
  });

  group('art', () {
    testWidgets('no art yet: the fallback tile (colour + icon + spark), never blank', (t) async {
      await t.pumpWidget(app(const SizedBox.square(
        dimension: 120,
        child: ChapterArt(subject: FSubject.svt, chapterId: '3001-ch1'),
      )));
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
      expect(find.byIcon(FSubject.svt.icon), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    });

    testWidgets('manifest entry: the picture is asked for; none on the phone -> fallback stays', (t) async {
      final asked = <String>[];
      await t.pumpWidget(app(ArtScope(
        manifest: ArtManifest.fromJson({
          'chapters': {'3001-ch1': {'square': 'v1/art/svt/3001-ch1_square.svg'}},
        }),
        loader: (url) async {
          asked.add(url);
          return null;
        },
        child: const SizedBox.square(
          dimension: 120,
          child: ChapterArt(subject: FSubject.svt, chapterId: '3001-ch1'),
        ),
      )));
      await t.pump();
      expect(asked, ['https://files.kampus-link.com/v1/art/svt/3001-ch1_square.svg']);
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
    });

    testWidgets('a broken picture never breaks the tile', (t) async {
      await t.pumpWidget(app(ArtScope(
        manifest: ArtManifest.fromJson({
          'chapters': {'x': {'wide': 'v1/art/x_wide.svg'}},
        }),
        loader: (url) async => Uint8List.fromList(utf8.encode('not an svg')),
        child: const SizedBox(width: 320, height: 120, child: ChapterArt(subject: null, chapterId: 'x', shape: ArtShape.wide)),
      )));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
    });
  });

  test('cache first: the saved home.json (with v2 shelves) is shown before the Worker answers', () async {
    final saved = jsonEncode({
      'v': 1,
      'shelves_v': 2,
      'shelves': [
        {'id': 'fix', 'type': 'list_rows', 'items': [{'id': 'q', 'title': {'ar': 'سؤال', 'fr': 'Question'}}]},
      ],
    });
    SharedPreferences.setMockInitialValues({homeCacheKey: saved, homeCacheAtKey: '2026-12-15T10:00:00.000'});
    final prefs = await SharedPreferences.getInstance();
    final answer = Completer<http.Response>();
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      homeFetchProvider.overrideWithValue((url, h) => answer.future),
      homeTokenProvider.overrideWithValue(() => 'tok'),
      homeFreshTokenProvider.overrideWithValue(() async => null),
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
    ]);
    addTearDown(c.dispose);
    final first = await c.read(homeProvider.future);
    expect(first.load, FLoad.ready);
    expect(serverShelves(first.feed, 'fr').single.items.single.title, 'Question');
    answer.complete(http.Response(jsonEncode({'v': 1, 'shelves': []}), 200));
    await c.read(homeProvider.notifier).refresh(lang: 'fr');
    expect(serverShelves(c.read(homeProvider).value!.feed, 'fr'), isEmpty);
  });
}
