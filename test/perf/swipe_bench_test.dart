// Card swipe frame times (founder 9 Dec: "swiping cards feels heavy").
//
// WHAT THIS MEASURES (test harness, NOT a phone): the CPU time of each
// frame (gesture + build + layout + paint recording) while a finger flicks
// through the Reels pager (flash cards + questions with maths) and the
// episode cards, 360x800 dp (dpr 2), normal and lite look. Each flick is
// SHORT and QUICK: 4 x 20 px in 4 frames (80 px = 10% of the screen,
// ~1250 px/s), then the frames until the card has settled.
// Also counted: how many flicks changed the card, and how many frames the
// settle took (the spring). JIT on the PC, so absolute numbers differ from
// a phone's AOT build: compare before / after, find the heavy frames.
//
// WHAT IT CANNOT MEASURE: GPU raster, vsync, thermal throttling. For the
// phone's own numbers: /diag "Card swipes" (last 5 swipes, build + raster).
//
// Run alone: flutter test test/perf/swipe_bench_test.dart
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart'
    show visibleModulesProvider;
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reels/reels_source.dart';
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _report = <String>[];

void _say(String s) {
  _report.add(s);
  // ignore: avoid_print
  print('BENCH $s');
}

const _front =
    r'Soit $f(x) = \frac{x^2 - 1}{x + 1}$. Calculer $\lim_{x \to -1} f(x)$ '
    r'et en déduire que $f$ est prolongeable par continuité en $-1$.';
const _back =
    r'$f(x) = \frac{(x-1)(x+1)}{x+1} = x - 1$ pour $x \neq -1$, donc '
    r'$\lim_{x \to -1} f(x) = -2$. **Prolongement** : $g(-1) = -2$.';

List<Reel> _reels() => [
  for (var i = 0; i < 30; i++)
    if (i % 3 == 2)
      QuestionReel(
        questionId: i,
        moduleId: 3001 + i % 4,
        lessonId: 5,
        prompt: '$_front ($i)',
        options: const [r'$-2$', r'$0$', r'$2$', r'$\infty$'],
        correct: 0,
        explanation: _back,
        language: 'fr',
      )
    else
      FlashReel(
        cardId: i,
        moduleId: 3001 + i % 4,
        lessonId: 5,
        front: '$_front ($i)',
        back: _back,
        language: 'fr',
      ),
];

class _Fixed implements ReelFeedSource {
  _Fixed(this.items);
  final List<Reel> items;
  @override
  Future<List<Reel>> load(String lang) async => items;
}

String _f(double v) => v.toStringAsFixed(2);

typedef _Run = ({
  List<double> swipe,
  List<double> after,
  int changed,
  double settle,
});

/// [n] short quick flicks (up = next card) on [target]. Per-frame ms,
/// split: [swipe] = from the first move until the card has settled (what
/// the finger feels), [after] = the frames after that (deferred work).
Future<_Run> _flicks(
  WidgetTester t,
  Finder target,
  PageController Function() pages, {
  int n = 12,
  Offset step = const Offset(0, -20),
}) async {
  final swipe = <double>[];
  final after = <double>[];
  final w = Stopwatch();
  var changed = 0;
  var settleFrames = 0;
  for (var k = 0; k < n; k++) {
    final before = pages().page!.round();
    final trace = <double>[];
    // real time stamps: the velocity tracker needs them (a fling)
    var ts = Duration(seconds: 10 + k);
    final g = await t.createGesture();
    await g.down(t.getCenter(target), timeStamp: ts);
    for (var i = 0; i < 4; i++) {
      w
        ..reset()
        ..start();
      ts += const Duration(milliseconds: 16);
      await g.moveBy(step, timeStamp: ts);
      await t.pump(const Duration(milliseconds: 16));
      swipe.add(w.elapsedMicroseconds / 1000);
      trace.add(swipe.last);
    }
    await g.up(timeStamp: ts);
    var moving = true;
    for (var f = 0; f < 90; f++) {
      w
        ..reset()
        ..start();
      await t.pump(const Duration(milliseconds: 16));
      final ms = w.elapsedMicroseconds / 1000;
      trace.add(ms);
      if (moving) {
        swipe.add(ms);
        settleFrames++;
        moving = pages().position.isScrollingNotifier.value;
      } else {
        after.add(ms);
      }
      if (!moving && !t.binding.hasScheduledFrame) break;
    }
    if (const bool.fromEnvironment('SWIPE_TRACE')) {
      // ignore: avoid_print
      print('flick $k: ${[for (final x in trace) x.toStringAsFixed(1)].join(' ')}');
    }
    if (pages().page!.round() != before) changed++;
    // a short pause between flicks, like a student reading
    await t.pump(const Duration(milliseconds: 300));
  }
  return (
    swipe: swipe,
    after: after,
    changed: changed,
    settle: settleFrames / n,
  );
}

String _stats(List<double> v) {
  if (v.isEmpty) return '0 frames';
  final times = List.of(v)..sort();
  final avg = times.reduce((a, b) => a + b) / times.length;
  final p90 = times[(times.length * 0.9).floor()];
  final over = times.where((x) => x > 16.7).length;
  return '${times.length} frames, avg ${_f(avg)} / p90 ${_f(p90)} / '
      'max ${_f(times.last)} ms, over 16.7 ms: $over';
}

void _line(String name, _Run r, int n) {
  _say(
    '$name: card changed on ${r.changed}/$n short flicks; '
    'settle ${_f(r.settle)} frames after release '
    '(${(r.settle * 16).round()} ms)\n'
    '  during swipes: ${_stats(r.swipe)}\n'
    '  after settle:  ${_stats(r.after)}',
  );
}

void main() {
  tearDownAll(() {
    // ignore: avoid_print
    print(
      '\n==== CARD SWIPE BENCH (test harness, not a phone) ====\n'
      '${_report.join('\n')}',
    );
  });

  for (final lite in [false, true]) {
    testWidgets('Reels swipes, lite=$lite', (t) async {
      t.view.physicalSize = const Size(720, 1600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = AppDatabase(NativeDatabase.memory());
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sharedPrefsProvider.overrideWithValue(prefs),
            isSignedInProvider.overrideWithValue(true),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            visibleModulesProvider.overrideWithValue(const AsyncData([])),
            reelFeedSourceProvider.overrideWithValue(_Fixed(_reels())),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) =>
                FhemtDeviceLite(lite: lite, child: child!),
            home: const ReelsPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final pager = find.byKey(const ValueKey('reels-pager'));
      PageController pages() => t.widget<PageView>(pager).controller!;
      // warm-up pass (JIT compiles on first use; a phone build is AOT)
      await _flicks(t, pager, pages, n: 4);
      await t.pumpAndSettle();
      final r = await _flicks(t, pager, pages);
      _line('Reels lite=$lite', r, 12);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
      await db.close();
    });

    testWidgets('Episode cards swipes, lite=$lite', (t) async {
      t.view.physicalSize = const Size(720, 1600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: FhemtTheme.light(),
          locale: const Locale('fr'),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: FhemtDeviceLite(
            lite: lite,
            child: FhemtLook(
              child: Scaffold(
                body: EpisodeCardsView(
                  cards: [
                    for (var i = 0; i < 30; i++)
                      (front: 'Carte $i : $_front', back: _back),
                  ],
                  accent: Colors.teal,
                  onDone: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final pager = find.byType(PageView);
      PageController pages() => t.widget<PageView>(pager).controller!;
      // episode cards swipe sideways: a quick flick to the left
      await _flicks(t, pager, pages, n: 4, step: const Offset(-20, 0));
      await t.pumpAndSettle();
      final r = await _flicks(t, pager, pages, step: const Offset(-20, 0));
      _line('Episode lite=$lite', r, 12);
      expect(t.takeException(), isNull);
    });
  }
}
