// Responsive check of the Phase 2 screens: small phone, normal phone, big phone, tablet; normal and larger text;
// Arabic and French. Real fonts (like the phone). Every layout overflow is collected and printed; the test fails
// when there is one.
//
//   flutter test test_screens/responsive_test.dart
//   flutter test test_screens/responsive_test.dart --update-goldens   (also writes docs/claude/screens/resp_*.png)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/home/home_view.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/streak.dart';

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
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic']),
    ('KaTeX_Math', ['Italic']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [for (final f in files) '$k/$fam-$f.ttf']);
  }
  // emoji (the phone has its own; Windows' font stands in for the pictures)
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

const sizes = {
  'small': Size(320, 568),
  'phone': Size(360, 780),
  'big': Size(412, 915),
  'tablet': Size(800, 1280),
};
const scales = [1.0, 1.3];

void main() {
  setUpAll(_loadFonts);
  final starter = jsonDecode(File('test_screens/fixtures/starter_se.json').readAsStringSync()) as Map<String, dynamic>;
  final feed = jsonDecode(File('test_screens/fixtures/feed_se_physics.json').readAsStringSync()) as Map;
  final index = jsonDecode(File('test_screens/fixtures/channels_index.json').readAsStringSync()) as Map;

  Map<String, Widget Function(String lang)> screens() => {
    'stream_pick': (_) => const StreamPickView(),
    'username': (_) => const UsernameView(suggestions: ['swift_comet42', 'calm_prism07', 'bold_atom11']),
    'quiz_answered': (lang) => QuizGameView(
      mode: GameMode.daily5,
      autoAdvance: false,
      questions: daily5FromJson(starter, lang),
      startIndex: 2,
      initialAnswers: const [0, 1, 0],
      showFeedbackNow: true,
    ),
    'match_result': (_) => const MatchResultView(you: 4, bot: 3),
    'daily5_done': (_) => const Daily5DoneView(score: 4, streakBefore: 6, surprise: true),
    'reminder': (_) => const SingleChildScrollView(child: ReminderPromptView()),
    'home': (_) => FhemtHomeView(feed: null, now: DateTime(2026, 12, 15, 18), streak: 12, streakToday: 0.6,
        onChannels: () {}, afterDaily5: OutlinedButton(onPressed: () {}, child: const Text('Défie un ami'))),
    'streak_sheet': (_) => const SingleChildScrollView(
      child: StreakSheetPreview(
        streak: 12,
        answersToday: 3,
        freezes: 2,
        week: [StreakDay.done, StreakDay.freeze, StreakDay.done, StreakDay.today, StreakDay.empty,
               StreakDay.empty, StreakDay.empty],
        weekLabels: ['L', 'M', 'M', 'J', 'V', 'S', 'D'],
      ),
    ),
    'join_channels': (lang) => JoinChannelsView(channels: [
      for (final c in asMaps(index['channels']))
        if (c['kind'] == 'subject') FhemtChannel.fromJson(c, lang),
    ]),
    'channel_list': (lang) => ChannelListView(now: DateTime(2026, 12, 15, 18), channels: [
      for (final c in asMaps(index['channels'])) FhemtChannel.fromJson({...c, 'joined': c['id'] == 'se-physics'}, lang),
    ]),
    'channel_feed': (lang) => ChannelFeedView(
      channel: FhemtChannel.fromJson({...asMaps(index['channels'])[3], 'joined': true}, lang),
      now: DateTime(2026, 12, 14, 22),
      posts: [
        for (final p in asMaps(feed['posts']))
          ?ChannelPost.fromJson({...p, 'reactions': {'👍': 14, '💡': 6}, 'my_choice': 1, 'counts': [9, 21, 6]}),
      ],
    ),
    'challenge_result': (_) => ChallengeResultView(challenge: Challenge({
      'code': 'ABCD23', 'title': 'chapter_check', 'subject': 'physics', 'size': 10,
      'results': [
        {'name': 'swift_comet42', 'score': 8, 'me': false},
        {'name': 'calm_prism07', 'score': 10, 'me': true},
      ],
    }), onRematch: () {}),
    'challenge_card': (_) => ChallengeShareView(challenge: Challenge({'code': 'ABCD23', 'title': 'revision_duel',
      'subject': 'maths', 'size': 10}), score: 9),
  };

  final problems = <String>[];

  for (final lang in ['ar', 'fr']) {
    for (final entry in screens().entries) {
      testWidgets('responsive ${entry.key} $lang', (t) async {
        for (final size in sizes.entries) {
          for (final scale in scales) {
            t.view.physicalSize = size.value * 2;
            t.view.devicePixelRatio = 2;
            await t.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: Locale(lang),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: FhemtFrame(child: Scaffold(body: entry.value(lang))),
              ),
            );
            await t.pump(const Duration(milliseconds: 400));
            final e = t.takeException();
            if (e != null) {
              final msg = '$e'.split('\n').first;
              problems.add('${entry.key} $lang ${size.key} x$scale: $msg');
            }
            if (autoUpdateGoldenFiles && scale == 1.3 && (size.key == 'small' || size.key == 'tablet')) {
              await expectLater(
                find.byType(MaterialApp),
                matchesGoldenFile('../docs/claude/screens/resp_${entry.key}_${size.key}_$lang.png'),
              );
            }
            await t.pumpWidget(const SizedBox()); // stop timers
            await t.pump(const Duration(seconds: 2));
          }
        }
        addTearDown(t.view.reset);
      });
    }
  }

  tearDownAll(() {
    // ignore: avoid_print
    print(problems.isEmpty ? 'RESPONSIVE: no overflow' : 'RESPONSIVE PROBLEMS:\n${problems.join('\n')}');
  });
}
