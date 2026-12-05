import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_widgets.dart';
import 'package:kampuslink/ui/fhemt/channels/post_cards.dart';
import 'package:kampuslink/ui/fhemt/gallery/design_gallery_page.dart';
import 'package:kampuslink/ui/fhemt/gallery/mock_data.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';
import 'package:kampuslink/ui/fhemt/streak.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

final _now = DateTime(2026, 12, 15, 20, 10);

Widget _wrap(
  Widget child, {
  String lang = 'en',
  bool dark = true,
  bool reduceMotion = false,
}) => MaterialApp(
  theme: dark ? FhemtTheme.dark() : FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: FhemtLook(
    forceReduceMotion: reduceMotion,
    child: Scaffold(body: child),
  ),
);

void main() {
  group('tokens', () {
    test('text tokens pass WCAG 4.5 on every surface, both themes', () {
      for (final c in [FhemtColors.dark, FhemtColors.light]) {
        for (final bg in [c.bg, c.surface, c.surfaceRaised, c.surfaceSunken]) {
          for (final fg in [c.text, c.textSoft, c.brandText]) {
            expect(
              contrast(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$fg on $bg',
            );
          }
        }
      }
    });

    test('subject colours made readable pass 4.5 on surfaces', () {
      for (final c in [FhemtColors.dark, FhemtColors.light]) {
        for (final sub in FSubject.values) {
          expect(
            contrast(c.readable(sub.color), c.surface),
            greaterThanOrEqualTo(4.5),
            reason: '${sub.name} ${c.brightness}',
          );
        }
      }
    });

    test('onColor picks a readable label colour', () {
      for (final sub in FSubject.values) {
        expect(
          contrast(FhemtColors.onColor(sub.color), sub.color),
          greaterThanOrEqualTo(4.5),
          reason: sub.name,
        );
      }
    });

    test('bac modules map to subjects; university keeps old accents', () {
      expect(subjectForModule(3002), FSubject.physics);
      expect(subjectForModule(3012), FSubject.physics);
      expect(subjectForModule(3014), FSubject.maths);
      expect(subjectForModule(997), FSubject.general);
      expect(FSubject.parse('svt'), FSubject.svt);
      expect(FSubject.parse('nope'), FSubject.general);
    });

    test('chapter accent: stable, CDN wins, bad CDN ignored', () {
      final a = chapterAccent(FSubject.physics, 3);
      expect(chapterAccent(FSubject.physics, 3), a);
      expect(chapterAccent(FSubject.physics, 4), isNot(a));
      expect(
        chapterAccent(FSubject.physics, 3, cdnAccent: '#112233'),
        const Color(0xFF112233),
      );
      expect(chapterAccent(FSubject.physics, 3, cdnAccent: 'red'), a);
    });

    test('numbers and times use Western digits', () {
      expect(fNum(182), '182');
      expect(fTime(DateTime(2026, 1, 1, 8, 5)), '08:05');
    });
  });

  group('home.json', () {
    test('mock survives a JSON round trip; unknown shelf skipped', () {
      final json = jsonDecode(jsonEncode(mockHomeJson(_now)));
      final feed = HomeFeed.fromJson(json as Map<String, dynamic>);
      expect(feed.version, 1);
      expect(
        feed.shelves.map((s) => s.type),
        isNot(contains('shelf_from_the_future')),
      );
      expect(feed.shelves.first.type, 'banner');
      expect(feed.shelves.length, 11);
    });

    test('broken input never crashes', () {
      expect(HomeFeed.fromJson({}).shelves, isEmpty);
      expect(
        HomeFeed.fromJson({
          'shelves': [
            1,
            'x',
            {'type': 5},
            {'id': 'a'},
          ],
        }).shelves,
        isEmpty,
      );
    });

    test('a count is drawn only when the server sent a real number', () {
      expect(realCount(38), 38);
      expect(realCount(null), isNull);
      expect(realCount('38'), isNull);
      expect(realCount(-1), isNull);
    });

    test('server text falls back to Arabic', () {
      expect(pickText({'ar': 'أ', 'en': 'A'}, 'fr'), 'أ');
      expect(pickText({'en': 'A'}, 'fr'), 'A');
      expect(pickText('plain', 'ar'), 'plain');
      expect(pickText(null, 'ar'), '');
    });
  });

  group('poll + live rules', () {
    test('percents add up to 100; results need 5 answers', () {
      final r = const PollResult(counts: [1, 1, 1]);
      expect(r.percents.fold(0, (a, b) => a + b), 100);
      expect(r.enough, isFalse);
      expect(const PollResult(counts: [3, 2]).enough, isTrue);
      expect(const PollResult(counts: [0, 0]).percents, [0, 0]);
    });

    test('live signal only from the real schedule', () {
      final now = _now;
      expect(LiveSignalState.fromSchedule(now: now).kind, LiveSignalKind.none);
      final soon = LiveSignalState.fromSchedule(
        now: now,
        nextStart: now.add(const Duration(minutes: 12)),
      );
      expect(soon.kind, LiveSignalKind.countdown);
      expect(soon.minutesLeft, 12);
      expect(
        LiveSignalState.fromSchedule(
          now: now,
          nextStart: now.add(const Duration(minutes: 45)),
        ).kind,
        LiveSignalKind.none,
      );
      expect(
        LiveSignalState.fromSchedule(
          now: now,
          nextStart: now.subtract(const Duration(minutes: 2)),
          liveUntil: now.add(const Duration(minutes: 20)),
        ).kind,
        LiveSignalKind.live,
      );
      expect(
        LiveSignalState.fromSchedule(now: now, nightWindow: true).kind,
        LiveSignalKind.night,
      );
    });

    test('milestone tiers', () {
      expect(bestMilestoneFor(2), 0);
      expect(bestMilestoneFor(8), 7);
      expect(nextMilestoneFor(8), 14);
      expect(nextMilestoneFor(400), isNull);
    });
  });

  group('widgets', () {
    testWidgets('poll: no % before answering, class % after', (tester) async {
      final data = {
        'question': 'Q?',
        'options': ['A', 'B'],
        'correct': 0,
        'counts': [6, 3],
      };
      await tester.pumpWidget(
        _wrap(PollPostCard(data: data, accent: FSubject.physics.color)),
      );
      expect(find.textContaining('%'), findsNothing);
      expect(find.text("Answer to see students' answers"), findsOneWidget);
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('60%'), findsOneWidget); // 6 of 10 (own answer counted)
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('10 answers'), findsOneWidget);
    });

    testWidgets('note: team message, no study buttons', (tester) async {
      await tester.pumpWidget(
        _wrap(
          NoteCard(
            data: const {
              'title': {'en': 'Welcome to Fhemt'},
              'text': {'en': 'Go at your own pace.'},
            },
            accent: FSubject.general.color,
          ),
        ),
      );
      expect(find.text('From the Fhemt team'), findsOneWidget);
      expect(find.text('Welcome to Fhemt'), findsOneWidget);
      expect(find.text('Go at your own pace.'), findsOneWidget);
      expect(find.text('Got it?'), findsNothing);
      expect(parsePostType('note'), PostType.note);
    });

    testWidgets('reactions sit side by side, not one per line', (tester) async {
      await tester.pumpWidget(
        _wrap(const ReactionBar(counts: {'👍': 18, '💡': 9})),
      );
      final a = tester.getRect(find.text('👍'));
      final b = tester.getRect(find.text('💡'));
      expect((a.center.dy - b.center.dy).abs(), lessThan(1));
    });

    testWidgets('poll: fewer than 5 answers -> no %', (tester) async {
      final data = {
        'question': 'Q?',
        'options': ['A', 'B'],
        'correct': 0,
        'counts': [1, 1],
      };
      await tester.pumpWidget(
        _wrap(PollPostCard(data: data, accent: FSubject.physics.color)),
      );
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      expect(find.textContaining('%'), findsNothing);
      expect(find.text("Students' answers after 5 answers"), findsOneWidget);
    });

    testWidgets('join screen: nothing pre-ticked, Skip visible', (
      tester,
    ) async {
      Set<String>? done;
      await tester.pumpWidget(
        _wrap(
          JoinChannelsView(
            channels: mockChannels(
              _now,
              'en',
            ).map((c) => c.copyWith(joined: false)).toList(),
            onDone: (ids) => done = ids,
          ),
        ),
      );
      expect(find.text('Skip'), findsNWidgets(2)); // top + bottom button
      expect(find.textContaining('Joined'), findsNothing);
      await tester.tap(find.text('Join').first);
      await tester.pump();
      expect(find.text('Continue (1)'), findsOneWidget);
      await tester.tap(find.text('Continue (1)'));
      expect(done, hasLength(1));
    });

    testWidgets('nav bar: 4 tabs, only the active one named', (tester) async {
      var tapped = -1;
      await tester.pumpWidget(
        _wrap(
          Align(
            alignment: Alignment.bottomCenter,
            child: FhemtNavBar(selectedIndex: 0, onSelected: (i) => tapped = i),
          ),
        ),
      );
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Study'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Study'));
      expect(tapped, 1);
    });

    testWidgets('nav bar: live dot still with reduce motion', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Align(
            alignment: Alignment.bottomCenter,
            child: FhemtNavBar(
              selectedIndex: 0,
              onSelected: _noop,
              live: LiveSignalState.live(),
            ),
          ),
          reduceMotion: true,
        ),
      );
      // No running animation -> settles.
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('Live now')), findsOneWidget);
    });

    testWidgets(
      'celebration shows the final number at once with reduce motion',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            MilestoneCelebration(milestone: 7, onContinue: () {}),
            reduceMotion: true,
          ),
        );
        await tester.pump();
        expect(find.text('7'), findsOneWidget);
      },
    );

    testWidgets('share card has no username', (tester) async {
      await tester.pumpWidget(_wrap(const StreakShareCard(streak: 7)));
      expect(find.textContaining('@'), findsNothing);
    });
  });

  group('gallery', () {
    for (final lang in ['ar', 'en']) {
      for (final section in gallerySections) {
        testWidgets('$section renders ($lang)', (tester) async {
          tester.view.physicalSize = const Size(412 * 3, 915 * 3);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            DesignGalleryPage(
              now: _now,
              initial: GalleryOptions(
                section: gallerySections.indexOf(section),
                lang: lang,
                dark: lang == 'ar',
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('home at text 1.3x, lite, offline', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        DesignGalleryPage(
          now: _now,
          initial: const GalleryOptions(
            section: 2,
            lang: 'ar',
            textScale: 1.3,
            lite: true,
            load: FLoad.offline,
            chrome: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });
  });
}

void _noop(int _) {}
