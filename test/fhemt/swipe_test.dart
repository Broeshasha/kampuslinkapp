// Swipe kit (founder 9 Dec: "swiping cards feels heavy; make it light and
// instant like TikTok / Instagram").
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/diag/frame_stats.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/motion.dart';
import 'package:kampuslink/ui/fhemt/swipe.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

class _Log {
  final changed = <int>[];
  final settled = <int>[];
  final built = <int>{};
}

Future<PageController> _pumpPager(
  WidgetTester t,
  _Log log, {
  bool lite = false,
}) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final pages = PageController();
  addTearDown(pages.dispose);
  await t.pumpWidget(
    MaterialApp(
      theme: FhemtTheme.light(),
      home: FhemtDeviceLite(
        lite: lite,
        child: Scaffold(
          body: SwipePager(
            pageViewKey: const ValueKey('pager'),
            label: 'test',
            controller: pages,
            scrollDirection: Axis.vertical,
            itemCount: 20,
            onPageChanged: log.changed.add,
            onSettled: log.settled.add,
            itemBuilder: (context, i) => SwipeSlot(
              index: i,
              builder: (context) {
                log.built.add(i);
                return GestureDetector(
                  // a tap target on the card (like tap-to-flip)
                  onTap: () {},
                  child: Center(child: Text('card $i')),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  return pages;
}

/// A gesture with real time stamps (the velocity tracker needs them):
/// [moves] steps of [step] px, [ms] apart, then up.
Future<void> _swipe(
  WidgetTester t, {
  required int moves,
  required double step,
  required int ms,
  bool pumpFrames = true,
}) async {
  var ts = const Duration(seconds: 1);
  final g = await t.createGesture();
  await g.down(const Offset(180, 400), timeStamp: ts);
  for (var i = 0; i < moves; i++) {
    ts += Duration(milliseconds: ms);
    await g.moveBy(Offset(0, -step), timeStamp: ts);
    if (pumpFrames) await t.pump(Duration(milliseconds: ms));
  }
  await g.up(timeStamp: ts);
}

/// [ms] of 60 fps frames.
Future<void> _frames(WidgetTester t, int ms) async {
  for (var i = 0; i < ms ~/ 16; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  group('swipeTargetPage', () {
    test('a flick turns the card whatever the distance', () {
      expect(swipeTargetPage(0.05, 900), 1);
      expect(swipeTargetPage(2.95, -900), 2);
      // came from 3, nudged forward, flicked back: back to 3
      expect(swipeTargetPage(3.05, -900), 3);
      expect(swipeTargetPage(3, 900), 4);
    });
    test('slow drag: past 30% turns, short springs back', () {
      expect(swipeTargetPage(0.35, 80), 1);
      expect(swipeTargetPage(0.2, 80), 0);
      expect(swipeTargetPage(0.65, -80), 0);
      expect(swipeTargetPage(0.8, -80), 1);
      // the finger stopped: nearest card
      expect(swipeTargetPage(0.45, 0), 0);
      expect(swipeTargetPage(0.55, 0), 1);
    });
  });

  test('the swipe spring is critically damped and snappy', () {
    final s = FSpring.swipe;
    // ratio 1 (no bounce-back), much stiffer than Flutter's default (100)
    expect(
      s.damping * s.damping,
      closeTo(4 * s.mass * s.stiffness, 1e-6),
    );
    expect(s.stiffness / s.mass, greaterThan(100 / 0.5 * 3));
  });

  testWidgets('a short quick flick (40 px) changes the card, fast', (t) async {
    final log = _Log();
    final pages = await _pumpPager(t, log);
    await _swipe(t, moves: 2, step: 20, ms: 16);
    // settles within ~0.4 s (Flutter's default page spring: ~0.9 s)
    await _frames(t, 400);
    expect(pages.position.isScrollingNotifier.value, isFalse);
    expect(pages.page, 1);
    expect(log.changed, [1]);
  });

  testWidgets('a slow short drag springs back', (t) async {
    final log = _Log();
    final pages = await _pumpPager(t, log);
    // 8 x 10 px, 100 ms apart = 100 px/s, 80 px (10%) of the card
    await _swipe(t, moves: 8, step: 10, ms: 100);
    await t.pumpAndSettle();
    expect(pages.page, 0);
    expect(log.changed, isEmpty);
  });

  testWidgets('the card follows the finger from the first pixel', (t) async {
    final log = _Log();
    final pages = await _pumpPager(t, log);
    final g = await t.startGesture(const Offset(180, 400));
    await g.moveBy(const Offset(0, -30));
    await t.pump();
    // the touch slop distance is not swallowed: 30 px of finger = 30 px
    expect(pages.position.pixels, 30);
    await g.moveBy(const Offset(0, -10));
    await t.pump();
    expect(pages.position.pixels, 40);
    await g.up();
    await t.pumpAndSettle();
  });

  testWidgets('no overshoot: a fast flick near the end stops on the card', (
    t,
  ) async {
    final log = _Log();
    final pages = await _pumpPager(t, log);
    // drag most of the way, then flick hard
    await _swipe(t, moves: 7, step: 100, ms: 16);
    var max = 0.0;
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      if (pages.position.pixels > max) max = pages.position.pixels;
    }
    expect(pages.page, 1);
    expect(max, lessThanOrEqualTo(800 + 0.5));
  });

  testWidgets('onSettled runs after the swipe, not in its frames', (t) async {
    final log = _Log();
    final pages = await _pumpPager(t, log);
    await _swipe(t, moves: 2, step: 20, ms: 16);
    var sawMovingWithSettle = false;
    for (var i = 0; i < 60 && pages.position.isScrollingNotifier.value; i++) {
      await t.pump(const Duration(milliseconds: 16));
      if (pages.position.isScrollingNotifier.value && log.settled.isNotEmpty) {
        sawMovingWithSettle = true;
      }
    }
    // the frame that ended the scroll did not save yet
    expect(log.settled, isEmpty);
    expect(log.changed, [1]);
    expect(sawMovingWithSettle, isFalse);
    await t.pump(const Duration(milliseconds: 16));
    expect(log.settled, [1]);
  });

  testWidgets('the next 2 cards are built before the swipe; a card that '
      'enters mid-swipe is built after it', (t) async {
    final log = _Log();
    await _pumpPager(t, log);
    expect(log.built, {0, 1, 2});
    expect(find.text('card 2', skipOffstage: false), findsOneWidget);
    // a slow drag to the middle: card 3 comes into the window, not built
    final g = await t.startGesture(const Offset(180, 600));
    await g.moveBy(const Offset(0, -300));
    await t.pump();
    expect(log.built, isNot(contains(3)));
    expect(
      find.byKey(const ValueKey('swipe-card-shape'), skipOffstage: false),
      findsOneWidget,
    );
    await g.moveBy(const Offset(0, -200));
    await g.up();
    await t.pumpAndSettle();
    expect(log.built, containsAll([3]));
    expect(find.text('card 3', skipOffstage: false), findsOneWidget);
  });

  testWidgets('lite look: same light swipe', (t) async {
    final log = _Log();
    final pages = await _pumpPager(t, log, lite: true);
    await _swipe(t, moves: 2, step: 20, ms: 16);
    await _frames(t, 400);
    expect(pages.page, 1);
  });

  testWidgets('tap on a card still works (no drag)', (t) async {
    var taps = 0;
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final pages = PageController();
    addTearDown(pages.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: SwipePager(
          label: 'test',
          controller: pages,
          itemCount: 3,
          itemBuilder: (context, i) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: Text('card $i'),
          ),
        ),
      ),
    );
    await t.tap(find.text('card 0'));
    expect(taps, 1);
    expect(pages.page, 0);
  });

  testWidgets('episode cards: a quick sideways flick, lite, counter moves', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: FhemtTheme.light(),
        locale: const Locale('en'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: FhemtDeviceLite(
          lite: true,
          child: Scaffold(
            body: EpisodeCardsView(
              cards: const [
                (front: 'One?', back: 'A'),
                (front: 'Two?', back: 'B'),
                (front: 'Three?', back: 'C'),
              ],
              accent: Colors.green,
              onDone: () {},
            ),
          ),
        ),
      ),
    );
    var ts = const Duration(seconds: 1);
    final g = await t.createGesture();
    await g.down(const Offset(250, 300), timeStamp: ts);
    for (var i = 0; i < 2; i++) {
      ts += const Duration(milliseconds: 16);
      await g.moveBy(const Offset(-20, 0), timeStamp: ts);
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up(timeStamp: ts);
    await t.pumpAndSettle();
    expect(find.text('Two?'), findsOneWidget);
    // tap to flip still works
    await t.tap(find.text('Two?'));
    await t.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
  });

  test('swipe frame stats are off unless enabled (founder / debug)', () {
    expect(SwipeFrames.enabled, isFalse);
    SwipeFrames.start('reels');
    SwipeFrames.stop();
    expect(SwipeFrames.history, isEmpty);
  });
}
