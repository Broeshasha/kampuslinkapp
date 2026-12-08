// Founder screenshots of "Channels like WhatsApp" (CHANNELS_WA_BRIEF): a channel opened at the "New messages"
// line, the "↓ N" button, the channel list with unread badges, the Home "Your channels" shelf with unread;
// Arabic and French, 360x800 (+ text 1.3 for the opened channel). CDN and Worker are faked; the physics posts
// are the builder's real output (fixtures/feed_se_physics.json) moved to "now"; the maths notes and the
// reaction counts are SAMPLE text for the picture only. Real screens show only real data.
//
//   flutter test test_screens/channels_wa_test.dart --update-goldens
//
// Writes C:/kampuslink/docs/claude/screens_home_v2/channels_<screen>_<lang>.png (never committed).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/channels/channel_reads.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = 'C:/kampuslink/docs/claude/screens_home_v2';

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
  await _font('NotoSans', ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf']);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic', 'BoldItalic']),
    ('KaTeX_Math', ['Italic', 'BoldItalic']),
    ('KaTeX_AMS', ['Regular']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [for (final f in files) '$k/$fam-$f.ttf']);
  }
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  final index = File('test_screens/fixtures/channels_index.json').readAsStringSync();
  final raw = jsonDecode(File('test_screens/fixtures/feed_se_physics.json').readAsStringSync())
      as Map<String, dynamic>;
  // the fixture's posts moved so that the newest is one hour old
  final now = DateTime.now();
  final posts = (raw['posts'] as List).cast<Map<String, dynamic>>();
  final last = DateTime.parse(posts.last['at'] as String);
  final shift = now.subtract(const Duration(hours: 1)).difference(last);
  final moved = [
    for (final p in posts)
      {...p, 'at': DateTime.parse(p['at'] as String).add(shift).toUtc().toIso8601String()},
  ];
  final feed = jsonEncode({...raw, 'posts': moved});
  String ago(int minutes) => now.subtract(Duration(minutes: minutes)).toUtc().toIso8601String();
  // SAMPLE maths notes (picture only)
  final mathsFeed = jsonEncode({
    'posts': [
      {
        'id': 'se-maths:s1', 'type': 'note', 'at': ago(300),
        'title': {'ar': 'سؤال اليوم: نهاية دالة كسرية', 'fr': 'Question du jour : limite d’une fonction rationnelle', 'en': 'Question of the day'},
        'text': {'ar': 'جرّبها قبل أن ترى الحل.', 'fr': 'Essaie avant de voir la solution.', 'en': 'Try it first.'},
      },
      {
        'id': 'se-maths:s2', 'type': 'note', 'at': ago(20),
        'title': {'ar': 'تذكير: الدوال الأسية', 'fr': 'Rappel : fonctions exponentielles', 'en': 'Reminder'},
        'text': {'ar': 'خمس دقائق تكفي.', 'fr': 'Cinq minutes suffisent.', 'en': 'Five minutes.'},
      },
    ],
  });
  // where the student stopped: after the 4th physics post (yesterday evening)
  final marks = jsonEncode({
    'se-physics': {'at': moved[3]['at'], 'post': moved[3]['id']},
    'official': {'at': now.toUtc().toIso8601String()},
    'countdown': {'at': now.toUtc().toIso8601String()},
  });

  Map<String, Object> counts() => {
    for (final p in moved)
      '${p['id']}': {
        'reactions': {'👍': 14, '💡': 6},
      },
  };

  for (final lang in ['ar', 'fr']) {
    Future<void> run(WidgetTester t, Widget page, {double scale = 1.0}) async {
      t.view.physicalSize = const Size(360 * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        myChannelsKey: jsonEncode({'official': false, 'se-physics': true, 'se-maths': false, 'se-svt': false}),
        ChannelReadStore.marksKey: marks,
        'channels_cache:v1/channels/se-maths/feed.json': mathsFeed,
        'channels_cache:v1/channels/se-physics/feed.json': feed,
      });
      final p = await SharedPreferences.getInstance();
      final repo = ChannelsRepository(
        prefs: p,
        token: () => 'tok',
        http: (method, url, headers, [body]) async => http.Response.bytes(
          utf8.encode(
            url.path.endsWith('index.json')
                ? index
                : url.path.endsWith('se-physics/feed.json')
                ? feed
                : url.path.endsWith('se-maths/feed.json')
                ? mathsFeed
                : url.path.endsWith('feed.json')
                ? '{"posts":[]}'
                : jsonEncode(counts()),
          ),
          200,
        ),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(p),
            bacStreamProvider.overrideWithValue('se'),
            channelsRepositoryProvider.overrideWithValue(repo),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: FhemtTheme.light(),
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FhemtLook(forceReduceMotion: true, child: page),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(WidgetTester t, String step) async {
      expect(t.takeException(), isNull); // nothing cut
      if (!autoUpdateGoldenFiles) return;
      Directory(_out).createSync(recursive: true);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(Uri.file('$_out/channels_${step}_$lang.png')),
      );
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 4));
    }

    testWidgets('feed opened at the line $lang', (t) async {
      await run(t, const ChannelFeedPage(channelId: 'se-physics'));
      await shot(t, 'feed_divider');
      await close(t);
    });

    testWidgets('feed opened at the line, text 1.3 $lang', (t) async {
      await run(t, const ChannelFeedPage(channelId: 'se-physics'), scale: 1.3);
      await shot(t, 'feed_divider_x13');
      await close(t);
    });

    testWidgets('feed scrolled up: ↓ N $lang', (t) async {
      await run(t, const ChannelFeedPage(channelId: 'se-physics'));
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, 500));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await shot(t, 'feed_down_button');
      await close(t);
    });

    testWidgets('channel list with badges $lang', (t) async {
      await run(t, const ChannelsPage());
      await shot(t, 'list_badges');
      await close(t);
    });

    testWidgets('Home shelf with unread $lang', (t) async {
      final ar = lang == 'ar';
      await run(
        t,
        Scaffold(
          body: HomeV2View(
            shelves: [
              HomeShelfV2(
                id: 'your_channels',
                kind: ShelfKind.channels,
                seeAll: '/channels',
                items: [
                  ShelfItem(
                    id: 'channel:se-maths',
                    title: ar ? 'الرياضيات · علوم تجريبية' : 'Mathématiques · Sciences exp.',
                    subtitle: ar ? 'تذكير: الدوال الأسية' : 'Rappel : fonctions exponentielles',
                    subject: FSubject.maths,
                    route: '/channels/se-maths',
                    kind: ItemKind.channel,
                    unread: 2,
                    at: now.subtract(const Duration(minutes: 20)),
                  ),
                  ShelfItem(
                    id: 'channel:se-physics',
                    title: ar ? 'العلوم الفيزيائية · علوم تجريبية' : 'Physique · Sciences exp.',
                    subtitle: ar ? 'درس اليوم: النشاط الإشعاعي' : 'Leçon du jour : la radioactivité',
                    subject: FSubject.physics,
                    route: '/channels/se-physics',
                    kind: ItemKind.channel,
                    unread: 4,
                    at: now.subtract(const Duration(hours: 1)),
                  ),
                ],
              ),
            ],
            chips: const [],
            chip: HomeChip.forYou,
            onChip: (_) {},
            now: now,
            unreadTotal: 6,
            onBell: () {},
            actions: ShelfActions(onItem: (_) {}, onMenu: (_) {}, onRoute: (_) {}),
          ),
        ),
      );
      await shot(t, 'home_shelf');
      await close(t);
    });
  }
}
