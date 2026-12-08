// Home v2 part 3 (premium feel): Pressable (scale, disabled, haptics
// switch), reduce motion / lite paths, confetti once a day, the empty
// state, pull-to-refresh, frame stats, stretch overscroll. Test data only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/diag/frame_stats.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/confetti.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart' show FLoad;
import 'package:kampuslink/ui/fhemt/celebrate.dart';
import 'package:kampuslink/ui/fhemt/empty_state.dart';
import 'package:kampuslink/ui/fhemt/fhemt_refresh.dart';
import 'package:kampuslink/ui/fhemt/haptics.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/motion.dart';
import 'package:kampuslink/ui/fhemt/skeleton.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(
  Widget child, {
  String lang = 'en',
  bool reduce = false,
  bool lite = false,
  double text = 1,
}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(disableAnimations: reduce, textScaler: TextScaler.linear(text)),
    child: c!,
  ),
  home: FhemtDeviceLite(
    lite: lite,
    child: FhemtLook(child: Scaffold(body: child)),
  ),
);

/// Haptic platform calls of the test.
List<MethodCall> recordHaptics(WidgetTester t) {
  final calls = <MethodCall>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call);
      return null;
    },
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

double scaleOf(WidgetTester t, Finder pressable) => t
    .widget<Transform>(
      find.descendant(of: pressable, matching: find.byType(Transform)).first,
    )
    .transform
    .entry(0, 0);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Haptics.enabled.value = true;
  });

  group('Pressable', () {
    testWidgets('shrinks to 0.96 while pressed, springs back, light haptic',
        (t) async {
      final haptics = recordHaptics(t);
      var taps = 0;
      await t.pumpWidget(
        app(
          Center(
            child: Pressable(
              key: const ValueKey('p'),
              onTap: () => taps++,
              child: const SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('p'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(scaleOf(t, find.byKey(const ValueKey('p'))), closeTo(0.96, 0.002));
      await g.up();
      await t.pumpAndSettle();
      expect(scaleOf(t, find.byKey(const ValueKey('p'))), closeTo(1, 0.001));
      expect(taps, 1);
      expect(haptics.single.arguments, 'HapticFeedbackType.lightImpact');
    });

    testWidgets('disabled: no shrink, no tap, no haptic, dimmed', (t) async {
      final haptics = recordHaptics(t);
      var taps = 0;
      await t.pumpWidget(
        app(
          Center(
            child: Pressable(
              key: const ValueKey('p'),
              enabled: false,
              dimWhenDisabled: true,
              onTap: () => taps++,
              child: const SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('p'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(scaleOf(t, find.byKey(const ValueKey('p'))), 1);
      await g.up();
      await t.pumpAndSettle();
      expect(taps, 0);
      expect(haptics, isEmpty);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('p')),
          matching: find.byType(Opacity),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Vibration switch off: no haptic anywhere (tap still works)',
        (t) async {
      final haptics = recordHaptics(t);
      await Haptics.setEnabled(false);
      haptics.clear();
      var taps = 0;
      await t.pumpWidget(
        app(
          Center(
            child: Pressable(
              key: const ValueKey('p'),
              onTap: () => taps++,
              child: const SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const ValueKey('p')));
      await t.pumpAndSettle();
      await Haptics.success();
      await Haptics.error();
      await Haptics.selection();
      expect(taps, 1);
      expect(haptics, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(Haptics.prefsKey), false);
    });

    testWidgets('wrapping a button: the button taps, the wrapper adds the feel',
        (t) async {
      final haptics = recordHaptics(t);
      var taps = 0;
      await t.pumpWidget(
        app(
          Center(
            child: Pressable(
              key: const ValueKey('p'),
              child: FilledButton(
                onPressed: () => taps++,
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      expect(taps, 1);
      expect(haptics, hasLength(1));
      expect(
        t.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('a scrolling finger is not a press (no haptic)', (t) async {
      final haptics = recordHaptics(t);
      await t.pumpWidget(
        app(
          ListView(
            children: [
              for (var i = 0; i < 20; i++)
                Pressable(
                  child: InkWell(
                    onTap: () {},
                    child: SizedBox(height: 80, child: Text('row $i')),
                  ),
                ),
            ],
          ),
        ),
      );
      await t.drag(find.text('row 2'), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(haptics, isEmpty);
    });

    testWidgets('reduce motion: no shrink (haptic kept)', (t) async {
      final haptics = recordHaptics(t);
      await t.pumpWidget(
        app(
          reduce: true,
          Center(
            child: Pressable(
              key: const ValueKey('p'),
              onTap: () {},
              child: const SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('p'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(scaleOf(t, find.byKey(const ValueKey('p'))), 1);
      await g.up();
      await t.pumpAndSettle();
      expect(haptics, hasLength(1));
    });
  });

  testWidgets('Settings "Vibration" switch turns haptics off and on', (t) async {
    recordHaptics(t);
    await t.pumpWidget(app(const HapticsTile()));
    expect(find.text('Vibration'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(Haptics.enabled.value, false);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(Haptics.enabled.value, true);
  });

  group('staggered entrance', () {
    testWidgets('fades in, then fully shown', (t) async {
      await t.pumpWidget(
        app(const StaggeredEntrance(index: 2, child: Text('shelf'))),
      );
      await t.pump(const Duration(milliseconds: 40));
      final early = t.widget<Opacity>(
        find.ancestor(of: find.text('shelf'), matching: find.byType(Opacity)),
      );
      expect(early.opacity, lessThan(0.2));
      await t.pumpAndSettle();
      final end = t.widget<Opacity>(
        find.ancestor(of: find.text('shelf'), matching: find.byType(Opacity)),
      );
      expect(end.opacity, 1);
    });

    testWidgets('reduce motion / play false / far items: still', (t) async {
      for (final w in [
        app(reduce: true, const StaggeredEntrance(index: 1, child: Text('a'))),
        app(const StaggeredEntrance(index: 1, play: false, child: Text('a'))),
        app(const StaggeredEntrance(index: 30, child: Text('a'))),
      ]) {
        await t.pumpWidget(w);
        expect(
          find.ancestor(of: find.text('a'), matching: find.byType(Opacity)),
          findsNothing,
        );
      }
    });
  });

  test('confetti gate: once per calendar day, again tomorrow', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final d = DateTime(2026, 12, 8, 9);
    expect(takeOncePerDay(prefs, planConfettiKey, d), isTrue);
    expect(takeOncePerDay(prefs, planConfettiKey, d.add(const Duration(hours: 12))), isFalse);
    expect(takeOncePerDay(prefs, planConfettiKey, DateTime(2026, 12, 9, 0, 5)), isTrue);
    expect(takeOncePerDay(prefs, planConfettiKey, DateTime(2026, 12, 9, 23)), isFalse);
  });

  group('Home', () {
    const done = HomeShelfV2(
      id: 'hero',
      kind: ShelfKind.hero,
      subject: FSubject.physics,
      data: {'title': 'Plan', 'done': true},
    );
    ShelfActions actions() => ShelfActions(
      onItem: (_) {},
      onMenu: (_) {},
      onRoute: (_) {},
      onBonus: () {},
    );
    Widget home({
      List<HomeShelfV2> shelves = const [done],
      bool celebrate = false,
      Future<void> Function()? onRefresh,
      FLoad load = FLoad.ready,
    }) => HomeV2View(
      shelves: shelves,
      chips: const [],
      chip: HomeChip.forYou,
      onChip: (_) {},
      actions: actions(),
      now: DateTime(2026, 12, 8, 12),
      celebrate: celebrate,
      onRefresh: onRefresh,
      load: load,
    );

    testWidgets('Done for today: confetti only when the page says so; none '
        'with reduce motion', (t) async {
      await t.pumpWidget(app(home(celebrate: true)));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('home-confetti')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ConfettiBurst),
          matching: find.byType(CustomPaint),
        ),
        findsWidgets,
      );
      await t.pumpAndSettle();

      await t.pumpWidget(app(home()));
      expect(find.byType(ConfettiBurst), findsNothing);

      await t.pumpWidget(app(reduce: true, home(celebrate: true)));
      await t.pump();
      expect(
        find.descendant(
          of: find.byType(ConfettiBurst),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });

    testWidgets('pull down: the ف mark shows and Home refreshes once',
        (t) async {
      t.view.physicalSize = const Size(400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var calls = 0;
      await t.pumpWidget(
        app(
          home(
            onRefresh: () async {
              calls++;
              await Future<void>.delayed(const Duration(milliseconds: 300));
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      // a small pull: nothing
      await t.drag(find.byKey(const ValueKey('home-feed')), const Offset(0, 60));
      await t.pumpAndSettle();
      expect(calls, 0);

      final g = await t.startGesture(const Offset(200, 300));
      for (var i = 0; i < 12; i++) {
        await g.moveBy(const Offset(0, 30));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.byKey(const ValueKey('fhemt-refresh-indicator')), findsOneWidget);
      await g.up();
      await t.pump();
      expect(calls, 1);
      expect(t.state<FhemtRefreshState>(find.byType(FhemtRefresh)).refreshing, isTrue);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.byKey(const ValueKey('fhemt-refresh-indicator')), findsNothing);
    });

    testWidgets('empty / error / offline Home: the illustrated state',
        (t) async {
      await t.pumpWidget(app(home(shelves: const [], load: FLoad.ready)));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('empty-empty')), findsOneWidget);

      var retried = 0;
      await t.pumpWidget(
        app(
          HomeV2View(
            shelves: const [],
            chips: const [],
            chip: HomeChip.forYou,
            onChip: (_) {},
            actions: actions(),
            now: DateTime(2026, 12, 8),
            load: FLoad.error,
            onRetry: () => retried++,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('empty-error')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('empty-action')));
      expect(retried, 1);

      await t.pumpWidget(app(home(shelves: const [], load: FLoad.offline)));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('empty-offline')), findsOneWidget);
    });
  });

  group('empty state widget', () {
    for (final lang in ['ar', 'fr']) {
      testWidgets('$lang, text 1.3, 360 wide: nothing cut, action works',
          (t) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        var n = 0;
        await t.pumpWidget(
          app(
            lang: lang,
            text: 1.3,
            SingleChildScrollView(
              child: FhemtEmptyState(
                art: EmptyArt.cards,
                title: 'A rather long title that has to wrap on a small phone',
                body: 'And a body line that is long enough to wrap two times '
                    'on a 360 dp phone with large text.',
                actionLabel: 'Go to Study',
                onAction: () => n++,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.tap(find.text('Go to Study'));
        expect(n, 1);
        expect(find.byType(CustomPaint), findsWidgets);
      });
    }

    testWidgets('no action label: no button; compact is smaller', (t) async {
      await t.pumpWidget(
        app(const FhemtEmptyState(art: EmptyArt.channels, title: 'x', compact: true)),
      );
      await t.pumpAndSettle();
      expect(find.byType(FilledButton), findsNothing);
      final big = t.getSize(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is EmptyArtPainter,
        ),
      );
      expect(big.width, lessThanOrEqualTo(96));
    });
  });

  testWidgets('lite: skeleton stands still (no shimmer shader), polish kept',
      (t) async {
    await t.pumpWidget(app(lite: true, const ListSkeleton()));
    expect(find.byType(ShaderMask), findsNothing);
    await t.pumpWidget(app(const ListSkeleton()));
    expect(find.byType(ShaderMask), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('stretch overscroll on Android lists', (t) async {
    await t.pumpWidget(
      MaterialApp(
        scrollBehavior: const FhemtScrollBehavior(),
        home: ListView(children: const [Text('a')]),
      ),
    );
    expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);
  });

  test('frame stats summary', () {
    final s = ScrollFrameStats.of(
      [for (var i = 1; i <= 10; i++) (i.toDouble(), i * 2.0)],
      DateTime(2026, 12, 8, 10),
    )!;
    expect(s.frames, 10);
    expect(s.buildAvg, 5.5);
    expect(s.buildMax, 10);
    expect(s.rasterP90, 18);
    expect(s.slow, 2); // raster 18 and 20 ms
    expect(s.line(), contains('10 frames'));
    expect(ScrollFrameStats.of(const [], DateTime(2026)), isNull);
  });
}
