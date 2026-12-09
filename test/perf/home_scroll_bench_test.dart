// Home v2 scroll frame times (premium feel, brief E: "measure and report
// Home scroll frame times").
//
// WHAT THIS MEASURES (test harness, NOT a phone): the CPU time of each
// frame's build + layout + paint recording while a finger drags the new
// Home (hero, 9 quick picks, 8 tall cards, 4 list shelves, progress row)
// at 360x800 dp (dpr 2), normal and lite look, Arabic. It runs in the
// Dart VM in JIT mode on the PC, so absolute numbers differ from a phone's
// AOT release build; use them to compare before / after a change and to
// find a frame that is far heavier than the others.
//
// WHAT IT CANNOT MEASURE: GPU raster (the second half of a real frame:
// shadows, clips, the tint gradient, image decode), vsync, thermal
// throttling. For the phone's own numbers: founder diagnostics (/diag)
// shows the last Home scrolls' FrameTiming (build AND raster per frame).
//
// Run alone: flutter test test/perf/home_scroll_bench_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

final _report = <String>[];

void _say(String s) {
  _report.add(s);
  // ignore: avoid_print
  print('BENCH $s');
}

const _subjects = [
  FSubject.maths,
  FSubject.physics,
  FSubject.svt,
  FSubject.chemistry,
  FSubject.philosophy,
  FSubject.english,
];

ShelfItem _item(String id, int i, {ItemKind kind = ItemKind.question}) =>
    ShelfItem(
      id: '$id:$i',
      title: 'عنوان العنصر رقم $i في هذا الرف',
      subtitle: 'الفيزياء · 5 دقائق',
      subject: _subjects[i % _subjects.length],
      chapterId: '300${i % 4 + 1}-ch${i + 1}',
      route: '/question/$i',
      kind: kind,
      minutes: 2,
      progress: (i % 10) / 10,
    );

List<HomeShelfV2> _fixtures() => [
  const HomeShelfV2(
    id: 'hero',
    kind: ShelfKind.hero,
    subject: FSubject.physics,
    data: {
      'title': '5 أسئلة بمستوى البكالوريا',
      'minutes': 5,
      'steps_done': 2,
      'steps_total': 5,
      'route': '/daily5',
    },
  ),
  HomeShelfV2(
    id: 'quick_picks',
    kind: ShelfKind.quickPicks,
    items: [for (var i = 0; i < 9; i++) _item('qp', i)],
  ),
  HomeShelfV2(
    id: 'cards',
    kind: ShelfKind.tallCards,
    items: [for (var i = 0; i < 8; i++) _item('c', i, kind: ItemKind.cards)],
  ),
  for (final k in [
    ShelfKind.listRows,
    ShelfKind.continueRow,
    ShelfKind.readyToLearn,
    ShelfKind.reviewSoon,
  ])
    HomeShelfV2(
      id: k.name,
      kind: k,
      items: [for (var i = 0; i < 4; i++) _item(k.name, i)],
    ),
  HomeShelfV2(
    id: 'progress',
    kind: ShelfKind.progress,
    items: [for (var i = 0; i < 6; i++) _item('p', i)],
  ),
];

Widget _home({required bool lite}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: const Locale('ar'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: FhemtDeviceLite(
    lite: lite,
    child: FhemtLook(
      child: Scaffold(
        body: HomeV2View(
          shelves: _fixtures(),
          chips: homeChips(
            const HomeStrings('ar'),
            const [(FSubject.maths, 'الرياضيات'), (FSubject.physics, 'الفيزياء')],
          ),
          chip: HomeChip.forYou,
          onChip: (_) {},
          actions: ShelfActions(
            onItem: (_) {},
            onMenu: (_) {},
            onRoute: (_) {},
            onHero: () {},
          ),
          now: DateTime(2026, 12, 8, 18),
          tintSubject: FSubject.physics,
          streak: 12,
          streakToday: 0.4,
          onRefresh: () async {},
        ),
      ),
    ),
  ),
);

String _f(double v) => v.toStringAsFixed(2);

/// Drag the feed up [steps] x 24 px, one frame (16 ms) per step, then let
/// it settle; returns each frame's time in ms.
Future<List<double>> _scroll(WidgetTester t, {int steps = 120}) async {
  final out = <double>[];
  final w = Stopwatch();
  final g = await t.startGesture(const Offset(180, 600));
  for (var i = 0; i < steps; i++) {
    w
      ..reset()
      ..start();
    await g.moveBy(Offset(0, i < steps / 2 ? -24 : 24));
    await t.pump(const Duration(milliseconds: 16));
    out.add(w.elapsedMicroseconds / 1000);
  }
  await g.up();
  for (var i = 0; i < 30; i++) {
    w
      ..reset()
      ..start();
    await t.pump(const Duration(milliseconds: 16));
    out.add(w.elapsedMicroseconds / 1000);
  }
  return out;
}

void main() {
  tearDownAll(() {
    // ignore: avoid_print
    print(
      '\n==== HOME SCROLL BENCH (test harness, not a phone) ====\n'
      '${_report.join('\n')}',
    );
  });

  for (final lite in [false, true]) {
    testWidgets('Home v2 scroll, lite=$lite', (t) async {
      t.view.physicalSize = const Size(720, 1600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_home(lite: lite));
      await t.pumpAndSettle();
      // warm-up pass (JIT compiles on first use; a phone build is AOT)
      await _scroll(t);
      await t.pumpAndSettle();
      final times = await _scroll(t)
        ..sort();
      final avg = times.reduce((a, b) => a + b) / times.length;
      final p90 = times[(times.length * 0.9).floor()];
      final over = times.where((x) => x > 16.7).length;
      _say(
        'Home v2 scroll lite=$lite: ${times.length} frames; '
        'avg ${_f(avg)} ms, p50 ${_f(times[times.length ~/ 2])} ms, '
        'p90 ${_f(p90)} ms, max ${_f(times.last)} ms; '
        'over 16.7 ms: $over',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }
}
