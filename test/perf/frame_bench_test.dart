// Test-harness measurements (NOT a real phone): build + layout + paint
// recording on the PC's CPU in `flutter test`, at 360x800 (dpr 2). GPU
// raster (blur cost) is not measured here. Use the numbers to compare
// before/after, not as phone frame times.
//
// Run alone: flutter test test/perf/frame_bench_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/json/json_isolate.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/demo_lesson.dart';
import 'package:kampuslink/render/lesson_view.dart';
import 'package:kampuslink/render/source_adapter.dart';
import 'package:kampuslink/ui/fhemt/gallery/mock_data.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/home/home_view.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;
import 'package:shared_preferences/shared_preferences.dart';

import 'low_end_test.dart' show bigJson;

final _report = <String>[];

void _say(String s) {
  _report.add(s);
  // ignore: avoid_print
  print('BENCH $s');
}

Future<Widget> _app(Widget child, {required bool lite}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    child: MaterialApp(
      theme: FhemtTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: FhemtDeviceLite(
        lite: lite,
        child: FhemtLook(child: Scaffold(body: child)),
      ),
    ),
  );
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(720, 1600);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

String _ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);

/// First frame, then [frames] frames of 16 ms: average / p90 / max.
Future<void> _measure(
  WidgetTester t,
  String name,
  Widget app, {
  int frames = 90,
}) async {
  // warm-up (the test VM compiles code on first use; a phone's release
  // build is compiled ahead of time), then the measured run
  await t.pumpWidget(app);
  await t.pump(const Duration(milliseconds: 16));
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 10));
  final w = Stopwatch()..start();
  await t.pumpWidget(app);
  final first = w.elapsed;
  final times = <int>[];
  for (var i = 0; i < frames; i++) {
    w.reset();
    await t.pump(const Duration(milliseconds: 16));
    times.add(w.elapsedMicroseconds);
  }
  times.sort();
  final avg = times.reduce((a, b) => a + b) / times.length / 1000;
  _say(
    '$name: first frame ${_ms(first)} ms; next $frames frames avg '
    '${avg.toStringAsFixed(2)} ms, p90 '
    '${(times[(times.length * 0.9).floor()] / 1000).toStringAsFixed(2)} ms, '
    'max ${(times.last / 1000).toStringAsFixed(2)} ms',
  );
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 10)); // let timers end
}

List<Map<String, dynamic>> _longLesson(int n) {
  final demo = blocksFromSourceChapter(demoChapter, 'ar');
  return [
    for (var i = 0; i < n; i++) {...demo[i % demo.length], 'id': 'b$i'},
  ];
}

List<PlayQuestion> _pool(int n) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:$i',
      kind: i < 4 ? 'boss' : const ['recall', 'concept', 'short_calc'][i % 3],
      level: i < 4 ? 3 : 1 + i % 3,
      prompt: 'Question $i?',
      options: ['right $i', 'wrong a$i', 'wrong b$i'],
      correct: 0,
      bacYear: i < 4 ? 2016 + i : null,
    ),
];

void main() {
  tearDownAll(() {
    // ignore: avoid_print
    print(
      '\n==== BENCH SUMMARY (test harness, not a phone) ====\n'
      '${_report.join('\n')}',
    );
  });

  final now = DateTime(2026, 12, 5, 19);
  for (final lite in [false, true]) {
    testWidgets('Home (mock home.json), lite=$lite', (t) async {
      _phone(t);
      await _measure(
        t,
        'home lite=$lite',
        await _app(
          FhemtHomeView(feed: HomeFeed.fromJson(mockHomeJson(now)), now: now),
          lite: lite,
        ),
      );
    });
  }

  testWidgets('World map (10 worlds)', (t) async {
    _phone(t);
    final worlds = [
      for (var n = 1; n <= 10; n++)
        MapWorld(
          world: buildWorld(
            chapterRef: 'chapter_$n',
            number: n,
            title: 'Chapter $n',
            questions: _pool(40),
            seed: 1,
          ),
          unlocked: n <= 3,
          records: n <= 2 ? {1: const LevelRecord(stars: 2)} : const {},
        ),
    ];
    await _measure(
      t,
      'world map',
      await _app(
        WorldMapView(subject: FSubject.svt, worlds: worlds, onPlay: (_, _) {}),
        lite: false,
      ),
      frames: 30,
    );
  });

  // Before = every block in the first frame (what the old LessonView did;
  // reproduced by resuming at the last block). After = the top first,
  // the rest a few blocks per frame.
  for (final before in [true, false]) {
    testWidgets(
      'Lesson 150 blocks, ${before ? 'before (all at once)' : 'after (progressive)'}',
      (t) async {
        _phone(t);
        final blocks = _longLesson(150);
        // warm-up: every block type built once (JIT), then measured
        await t.pumpWidget(
          await _app(
            LessonView(blocks: blocks, language: 'ar', initialBlockId: 'b149'),
            lite: false,
          ),
        );
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
        final w = Stopwatch()..start();
        await t.pumpWidget(
          await _app(
            LessonView(
              blocks: blocks,
              language: 'ar',
              initialBlockId: before ? 'b149' : null,
            ),
            lite: false,
          ),
        );
        final first = w.elapsed;
        var worst = Duration.zero;
        var frames = 0;
        while (t.binding.hasScheduledFrame && frames < 200) {
          final f = Stopwatch()..start();
          await t.pump(const Duration(milliseconds: 16));
          if (f.elapsed > worst) worst = f.elapsed;
          frames++;
        }
        _say(
          'lesson 150 blocks ${before ? 'BEFORE' : 'AFTER '}: first frame '
          '${_ms(first)} ms, then $frames frames (worst ${_ms(worst)} ms), '
          'all built after ${_ms(w.elapsed)} ms',
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  for (final kb in [784, 3000]) {
    test('$kb KB JSON: UI thread blocked inline vs isolate', () async {
      final text = bigJson(kb);
      // inline (before): the UI isolate is busy for the whole decode
      final w = Stopwatch()..start();
      for (var i = 0; i < 3; i++) {
        jsonDecode(text);
      }
      final inline = w.elapsedMicroseconds / 3 / 1000;
      // isolate (after): the longest gap between two 1 ms ticks of the UI
      // event loop while the decode runs elsewhere
      var worstGap = 0;
      var last = DateTime.now().microsecondsSinceEpoch;
      final tick = Timer.periodic(const Duration(milliseconds: 1), (_) {
        final n = DateTime.now().microsecondsSinceEpoch;
        if (n - last > worstGap) worstGap = n - last;
        last = n;
      });
      w.reset();
      for (var i = 0; i < 3; i++) {
        await decodeJsonText(text);
      }
      final total = w.elapsedMicroseconds / 3 / 1000;
      tick.cancel();
      _say(
        'json $kb KB: inline blocks the UI ${inline.toStringAsFixed(1)} ms; '
        'isolate: ${total.toStringAsFixed(1)} ms wall, longest UI stall '
        '${(worstGap / 1000).toStringAsFixed(1)} ms (Windows timer step ~16 ms)',
      );
    });
  }
}
