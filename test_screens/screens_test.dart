// Founder screenshots of every Phase 2 screen and state (Arabic + French,
// 360x780 phone). Writes docs/claude/screens/<screen>_<state>_<lang>.png.
//
// Make / refresh the PNGs:
//   flutter test test_screens --update-goldens
// Check nothing changed:
//   flutter test test_screens
//
// Real fonts are loaded (Cairo, Noto, Material icons; emoji from Windows
// when present) so the PNGs look like the phone, not test boxes.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart';
import 'package:kampuslink/ui/fhemt/channels/post_cards.dart';
import 'package:kampuslink/ui/fhemt/gallery/design_gallery_page.dart';
import 'package:kampuslink/ui/fhemt/study/study_views.dart';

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

/// What to do before the picture: scroll, tap...
typedef _Act = Future<void> Function(WidgetTester tester);

class _Shot {
  const _Shot(
    this.screen,
    this.state,
    this.section, {
    this.load = FLoad.ready,
    this.extra = '',
    this.act,
    this.settle = const Duration(milliseconds: 600),
    this.reduceMotion = false,
  });

  final bool reduceMotion;

  final String screen, state, section;
  final FLoad load;
  final String extra;
  final _Act? act;
  final Duration settle;
}

Future<void> _scroll(WidgetTester t, double by) async {
  await t.drag(find.byType(Scrollable).first, Offset(0, -by));
  await t.pump(const Duration(milliseconds: 400));
}

final _shots = <_Shot>[
  const _Shot('nav', 'states', 'nav'),
  const _Shot('home', 'ready', 'home'),
  _Shot('home', 'ready-2', 'home', act: (t) => _scroll(t, 640)),
  _Shot('home', 'ready-3', 'home', act: (t) => _scroll(t, 1280)),
  _Shot('home', 'ready-4', 'home', act: (t) => _scroll(t, 1920)),
  const _Shot('home', 'loading', 'home', load: FLoad.loading),
  const _Shot('home', 'empty', 'home', extra: 'empty'),
  const _Shot('home', 'offline', 'home', load: FLoad.offline),
  const _Shot('home', 'error', 'home', load: FLoad.error),
  const _Shot('channels', 'ready', 'channels'),
  const _Shot('channels', 'empty', 'channels', extra: 'empty'),
  const _Shot('channels', 'loading', 'channels', load: FLoad.loading),
  const _Shot('channels', 'offline', 'channels', load: FLoad.offline),
  const _Shot('channels', 'error', 'channels', load: FLoad.error),
  const _Shot('feed', 'ready', 'feed'),
  _Shot('feed', 'ready-2', 'feed', act: (t) => _scroll(t, 640)),
  _Shot('feed', 'ready-3', 'feed', act: (t) => _scroll(t, 1280)),
  _Shot('feed', 'ready-4', 'feed', act: (t) => _scroll(t, 1920)),
  _Shot(
    'feed',
    'poll-answered',
    'feed',
    act: (t) async {
      final poll = find.byType(PollPostCard);
      await t.scrollUntilVisible(
        poll,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(
        find.descendant(of: poll, matching: find.byType(InkWell)).first,
      );
      await t.pump(const Duration(milliseconds: 600));
    },
  ),
  _Shot(
    'feed',
    'still-lost',
    'feed',
    act: (t) async {
      final card = find.byType(SimpleExplanationCard);
      await t.tap(
        find.descendant(of: card, matching: find.byType(OutlinedButton)).first,
      );
      await t.pump(const Duration(milliseconds: 300));
    },
  ),
  _Shot(
    'feed',
    'session-upcoming',
    'feed',
    extra: 'upcoming',
    act: (t) => _scroll(t, 4000),
  ),
  const _Shot('feed', 'loading', 'feed', load: FLoad.loading),
  const _Shot('feed', 'empty', 'feed', extra: 'empty'),
  const _Shot('feed', 'offline', 'feed', load: FLoad.offline),
  const _Shot('feed', 'error', 'feed', load: FLoad.error),
  const _Shot('join', 'ready', 'join'),
  _Shot(
    'join',
    'two-joined',
    'join',
    act: (t) async {
      final join = find.byType(OutlinedButton);
      await t.tap(join.at(0));
      await t.pump();
      await t.tap(find.byType(OutlinedButton).at(0));
      await t.pump(const Duration(milliseconds: 300));
    },
  ),
  const _Shot('join', 'offline', 'join', load: FLoad.offline),
  const _Shot('streak', 'parts', 'streak'),
  _Shot('streak', 'parts-2', 'streak', act: (t) => _scroll(t, 700)),
  const _Shot('streak', 'sheet', 'streak', extra: 'sheet'),
  const _Shot(
    'streak',
    'celebration',
    'streak',
    extra: 'celebrate',
    settle: Duration(milliseconds: 1600),
  ),
  const _Shot('home', 'spotlight-new-student', 'home', extra: 'new'),
  const _Shot('home', 'reduce-motion', 'home', reduceMotion: true),
  const _Shot('subjects', 'ready', 'subjects'),
  _Shot('subjects', 'ready-2', 'subjects', act: (t) => _scroll(t, 500)),
  const _Shot('subjects', 'loading', 'subjects', load: FLoad.loading),
  const _Shot('subjects', 'offline', 'subjects', load: FLoad.offline),
  const _Shot('subjects', 'error', 'subjects', load: FLoad.error),
  const _Shot('subject', 'ready', 'subject'),
  const _Shot('subject', 'loading', 'subject', load: FLoad.loading),
  const _Shot('subject', 'offline', 'subject', load: FLoad.offline),
  const _Shot('unit', 'downloading', 'unit'),
  const _Shot('unit', 'not-downloaded-mobile-data', 'unit', extra: 'mobile'),
  const _Shot('unit', 'downloaded', 'unit', extra: 'done'),
  _Shot('unit', 'lessons', 'unit', extra: 'done', act: (t) => _scroll(t, 400)),
  const _Shot('lesson', 'top', 'lesson'),
  _Shot('lesson', 'check-question', 'lesson', act: (t) => _scroll(t, 700)),
  _Shot(
    'lesson',
    'check-answered',
    'lesson',
    act: (t) async {
      final card = find.byType(CheckQuestionCard).first;
      await t.scrollUntilVisible(
        card,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(
        find.descendant(of: card, matching: find.byType(InkWell)).first,
      );
      await t.pump(const Duration(milliseconds: 400));
    },
  ),
  const _Shot('exam', 'start', 'exam'),
  const _Shot('exam', 'question', 'exam', extra: 'question'),
  const _Shot('exam', 'answer-on-paper', 'exam', extra: 'paper'),
  const _Shot('exam', 'summary', 'exam', extra: 'summary'),
  const _Shot('onboarding', 'stream', 'onboarding'),
  const _Shot('onboarding', 'username', 'onboarding', extra: 'username'),
  const _Shot('match', 'question', 'match'),
  const _Shot('match', 'answered', 'match', extra: 'answered'),
  const _Shot(
    'match',
    'won',
    'match',
    extra: 'won',
    settle: Duration(milliseconds: 300),
  ),
  const _Shot('match', 'so-close', 'match', extra: 'lost'),
  const _Shot('daily5', 'question', 'daily5'),
  const _Shot('daily5', 'right', 'daily5', extra: 'right'),
  const _Shot('daily5', 'wrong', 'daily5', extra: 'wrong'),
  const _Shot('daily5', 'combo', 'daily5', extra: 'combo'),
  const _Shot(
    'daily5',
    'done',
    'daily5',
    extra: 'done',
    settle: Duration(milliseconds: 1200),
  ),
  const _Shot(
    'daily5',
    'done-surprise',
    'daily5',
    extra: 'done-surprise',
    settle: Duration(milliseconds: 1200),
  ),
  const _Shot('daily5', 'reminder-prompt', 'daily5', extra: 'reminder'),
  const _Shot('daily5', 'home-card', 'daily5', extra: 'card'),
  const _Shot(
    'daily5',
    'home-card-offline',
    'daily5',
    extra: 'card',
    load: FLoad.offline,
  ),
  const _Shot('daily5', 'push-texts', 'daily5', extra: 'push'),
  const _Shot('daily5', 'sound-setting', 'daily5', extra: 'settings'),
  const _Shot('reels', 'zero-videos', 'reels'),
  const _Shot('reels', 'with-videos', 'reels', extra: 'videos'),
  const _Shot('reels', 'silent-full-captions', 'reels', extra: 'silent'),
  const _Shot('reels', 'mobile-data-cover', 'reels', extra: 'mobile'),
  const _Shot('reels', 'predict-pause', 'reels', extra: 'predict'),
  const _Shot('reels', 'read-it-instead', 'reels', extra: 'stalled'),
  const _Shot('reels', 'quiz-after-video', 'reels', extra: 'video-quiz'),
  const _Shot('reels', 'flash-card-back', 'reels', extra: 'flash-back'),
  const _Shot('reels', 'carousel', 'reels', extra: 'carousel'),
  const _Shot('reels', 'did-you-know', 'reels', extra: 'fact'),
  const _Shot(
    'reels',
    'offline',
    'reels',
    extra: 'videos',
    load: FLoad.offline,
  ),
  const _Shot('me', 'guest-new', 'me'),
  const _Shot('me', 'guest-day3', 'me', extra: 'guest-day3'),
  _Shot(
    'me',
    'guest-day3-2',
    'me',
    extra: 'guest-day3',
    act: (t) => _scroll(t, 640),
  ),
  const _Shot('me', 'saved-day10', 'me', extra: 'saved-day10'),
  _Shot(
    'me',
    'saved-day10-2',
    'me',
    extra: 'saved-day10',
    act: (t) => _scroll(t, 640),
  ),
  _Shot(
    'me',
    'saved-day10-3',
    'me',
    extra: 'saved-day10',
    act: (t) => _scroll(t, 1280),
  ),
  _Shot(
    'me',
    'saved-day10-4',
    'me',
    extra: 'saved-day10',
    act: (t) => _scroll(t, 1920),
  ),
  _Shot(
    'me',
    'settings',
    'me',
    extra: 'saved-day10',
    act: (t) => _scroll(t, 2560),
  ),
  const _Shot('me', 'offline', 'me', extra: 'saved-day10', load: FLoad.offline),
  const _Shot('me', 'avatar-picker', 'me', extra: 'avatar'),
  const _Shot('tokens', 'colours', 'tokens'),
  _Shot('tokens', 'type', 'tokens', act: (t) => _scroll(t, 700)),
];

void main() {
  setUpAll(_loadFonts);

  for (final lang in ['ar', 'fr']) {
    for (final s in _shots) {
      final name = '${s.screen}_${s.state}_$lang';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(360 * 2, 780 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          DesignGalleryPage(
            now: DateTime(2026, 12, 15, 20, 10),
            initial: GalleryOptions(
              section: gallerySections.indexOf(s.section),
              lang: lang,
              load: s.load,
              extra: s.extra,
              chrome: false,
              reduceMotion: s.reduceMotion,
            ),
          ),
        );
        await tester.pump(s.settle);
        if (s.act != null) await s.act!(tester);
        await expectLater(
          find.byType(DesignGalleryPage),
          matchesGoldenFile('../docs/claude/screens/$name.png'),
        );
      });
    }
  }
}
