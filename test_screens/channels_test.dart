// Founder screenshots of the REAL channel screens (job 5), Arabic and French, 360x780. CDN and Worker are faked;
// the posts are the builder's real output (fixtures/feed_se_physics.json, 2 days); the counts below are SAMPLE
// numbers for the picture only.
//
//   flutter test test_screens/channels_test.dart --update-goldens
//
// Writes docs/claude/screens/job5_<step>_<lang>.png.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final feed = File('test_screens/fixtures/feed_se_physics.json').readAsStringSync();

  // SAMPLE counts for the picture (the app shows only what the Worker sends)
  Map<String, Object> counts() {
    final posts = (jsonDecode(feed)['posts'] as List).cast<Map<String, dynamic>>();
    return {
      for (final p in posts)
        '${p['id']}': {
          'reactions': {'👍': 14, '💡': 6},
          if (p['type'] == 'poll' && '${p['id']}'.contains('12-13')) ...{
            'my_choice': 1,
            'poll_counts': [9, 21, 6, 4],
          },
        },
    };
  }

  for (final lang in ['ar', 'fr']) {
    Future<void> run(WidgetTester t, Widget page, {Map<String, Object> prefs = const {}}) async {
      t.view.physicalSize = const Size(360 * 2, 780 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // test_screens/ is not test/: the analyzer does not see a test here
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues(prefs);
      final p = await SharedPreferences.getInstance();
      final repo = ChannelsRepository(
        prefs: p,
        now: () => DateTime.parse('2026-12-14T22:00:00+01:00'),
        token: () => 'tok',
        http: (method, url, headers, [body]) async => http.Response.bytes(
          utf8.encode(
            url.path.endsWith('index.json')
                ? index
                : url.path.endsWith('feed.json')
                ? feed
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
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page,
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(WidgetTester t, String step) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/claude/screens/job5_${step}_$lang.png'),
    );

    testWidgets('job5 list $lang', (t) async {
      await run(t, const ChannelsPage(), prefs: {myChannelsKey: jsonEncode({'se-physics': false})});
      await shot(t, '1-list');
    });

    testWidgets('job5 feed $lang', (t) async {
      await run(t, const ChannelFeedPage(channelId: 'se-physics'),
          prefs: {myChannelsKey: jsonEncode({'se-physics': true})});
      await shot(t, '2-feed-top');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1200));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await shot(t, '3-feed-poll');
    });
  }
}
