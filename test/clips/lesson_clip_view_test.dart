// Lesson clips (+22) on screen, with a fake player.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart' show isSignedInProvider;
import 'package:kampuslink/core/config/app_config.dart' show packageInfoProvider;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/device/device_class.dart' show liteLookProvider;
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/clips/clip_files.dart';
import 'package:kampuslink/data/clips/clip_providers.dart';
import 'package:kampuslink/data/clips/lesson_clips.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart' show appDatabaseProvider;
import 'package:kampuslink/features/lesson/lesson_clip_view.dart';
import 'package:kampuslink/features/lesson/lesson_reader_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/lesson_view.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../data/content_v2_study_test.dart' show v2Lesson;
import 'lesson_clips_test.dart' show clipJson, place, placements;

class _Player extends VideoPlayerController {
  _Player(this.path) : super.networkUrl(Uri.parse('https://example.invalid/x.mp4'));
  final String path;
  static final all = <_Player>[];
  static var live = 0, most = 0;
  static bool broken = false;

  /// Opening takes until this is done.
  static Completer<void>? gate;
  double? volume;
  bool looping = false, gone = false;
  int seeks = 0;

  static void reset() {
    all.clear();
    live = most = 0;
    broken = false;
    gate = null;
  }

  @override
  Future<void> initialize() async {
    all.add(this);
    live++;
    if (live > most) most = live;
    if (broken) throw StateError('no decoder');
    await gate?.future;
    value = value.copyWith(isInitialized: true, duration: const Duration(seconds: 14), size: const Size(1280, 720));
  }

  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setLooping(bool v) async => looping = v;
  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration p) async => seeks++;
  @override
  Future<void> dispose() async {
    if (!gone) live--;
    gone = true;
    await super.dispose();
  }
}

class _Files implements ClipFiles {
  final saved = <String>{};
  final fetched = <String>[];
  bool offline = false;

  @override
  Future<String?> savedVideo(LessonClip c) async => saved.contains(c.videoFile) ? '/clips/${c.videoFile}' : null;
  @override
  Future<Uint8List?> savedPoster(LessonClip c) async => saved.contains(c.posterFile) ? _png : null;
  @override
  Future<String?> video(LessonClip c) async {
    if (saved.contains(c.videoFile)) return '/clips/${c.videoFile}';
    if (offline) return null;
    fetched.add(c.videoUrl);
    saved.add(c.videoFile);
    return '/clips/${c.videoFile}';
  }

  @override
  Future<Uint8List?> poster(LessonClip c) async {
    if (saved.contains(c.posterFile)) return _png;
    if (offline) return null;
    fetched.add(c.posterUrl);
    return _png;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

String full(String id) => id.contains('-') ? id : 'SVT-$id';
LessonClip clip(String id) => LessonClip.parse(full(id), clipJson(full(id)))!;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late _Files files;
  late List<String> events;
  late SharedPreferences prefs;
  var wifi = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    _Player.reset();
    files = _Files();
    events = [];
    wifi = true;
  });

  Widget view(String id) => LessonClipView(
    clip: clip(id),
    onShown: () => events.add('$id shown'),
    onPlayed: () => events.add('$id played'),
    onReplayed: () => events.add('$id replayed'),
  );

  Future<void> pump(WidgetTester t, Widget child, {bool still = false, bool lite = false, String lang = 'ar'}) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          if (lite) liteLookProvider.overrideWithValue(true),
          clipFilesProvider.overrideWithValue(files),
          clipAutoDataProvider.overrideWithValue(() async => wifi),
          clipControllerFactoryProvider.overrideWithValue(_Player.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: FhemtLook(forceReduceMotion: still, child: Scaffold(body: child)),
        ),
      ),
    );
    await settle(t);
  }

  Finder box(String id) => find.byKey(ValueKey('clip-${full(id)}'));
  bool playing(int i) => _Player.all[i].value.isPlaying;

  testWidgets('Wi-Fi: poster, then silent and looping by itself; the size never changes', (t) async {
    await pump(t, ListView(children: [view('A')]));
    expect(find.byKey(const ValueKey('clip-poster')), findsOneWidget);
    final size = t.getSize(box('A'));
    expect(size.width / size.height, closeTo(16 / 9, 0.01));
    final p = _Player.all.single;
    expect((p.volume, p.looping, playing(0)), (0, true, true));
    expect(p.path, '/clips/SVT-A_1a2b3c4d.mp4');
    expect(events, ['A shown', 'A played']);
    expect(t.getSize(box('A')), size);
    expect(t.takeException(), isNull);
  });

  testWidgets('tap: pause; tap again: from the start', (t) async {
    await pump(t, ListView(children: [view('A')]));
    await t.tap(box('A'));
    await settle(t);
    expect(playing(0), isFalse); // and it does not start again by itself
    expect(find.byIcon(Icons.replay_rounded), findsOneWidget);
    await t.tap(box('A'));
    await settle(t);
    expect(playing(0), isTrue);
    expect(_Player.all.single.seeks, 1);
    expect(events, ['A shown', 'A played', 'A replayed']);
  });

  testWidgets('scrolled away: pause, then the player is given back; back again: it plays', (t) async {
    await pump(t, ListView(children: [view('A'), const SizedBox(height: 3000)]));
    final h = t.getSize(box('A')).height;
    final s = t.state<ScrollableState>(find.byType(Scrollable)).position;
    s.jumpTo(h * 0.3); // 70 % left on screen
    await settle(t);
    expect(playing(0), isTrue);
    s.jumpTo(h * 0.5);
    await settle(t);
    expect(playing(0), isFalse);
    s.jumpTo(h + 60);
    await settle(t);
    expect(_Player.live, 0);
    s.jumpTo(0);
    await settle(t);
    expect(_Player.all.last.value.isPlaying, isTrue);
    expect(events, ['A shown', 'A played']); // once per opening
  });

  group('scrolling stays smooth', () {
    Future<ScrollPosition> six(WidgetTester t) async {
      await pump(t, SingleChildScrollView(child: Column(children: [
        for (var i = 0; i < 6; i++) ...[view('C$i'), const SizedBox(height: 700)],
      ])));
      return t.state<ScrollableState>(find.byType(Scrollable)).position;
    }

    testWidgets('no player is created, closed or started, and no clip fetched, while the list moves', (t) async {
      final s = await six(t);
      expect(_Player.live, 1); // the first one plays
      final fetched = files.fetched.where((f) => f.contains('.mp4')).length;
      for (final ms in [6000, 1200]) {
        // slowly, then fast
        for (final to in [s.maxScrollExtent, 0.0]) {
          unawaited(s.animateTo(to, duration: Duration(milliseconds: ms), curve: Curves.linear));
          await t.pump();
          for (var at = 0; at < ms - 50; at += 50) {
            await t.pump(const Duration(milliseconds: 50));
            expect(_Player.all.length, 1);
            expect(_Player.live, 1);
            expect(playing(0), isFalse); // and none is being played
          }
        }
      }
      expect(files.fetched.where((f) => f.contains('.mp4')).length, fetched);
      await settle(t);
    });

    testWidgets('a playing clip stands still while the list moves, then goes on from the same place', (t) async {
      final s = await six(t);
      final p = _Player.all.single;
      expect(playing(0), isTrue);
      unawaited(s.animateTo(40, duration: const Duration(seconds: 1), curve: Curves.linear));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 18; i++) {
        expect(playing(0), isFalse);
        expect(find.byType(VideoPlayer), findsOneWidget); // its last picture
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pump(const Duration(milliseconds: 100));
      expect(playing(0), isFalse); // still for less than 250 ms
      await t.pump(const Duration(milliseconds: 300));
      expect(playing(0), isTrue);
      expect((p.seeks, _Player.all.length), (0, 1));
      expect(events.where((e) => e.startsWith('C0')), ['C0 shown', 'C0 played']); // counted once
    });

    testWidgets('paused by the student: scrolling does not start it again', (t) async {
      final s = await six(t);
      await t.tap(box('C0'));
      await settle(t);
      s.jumpTo(20);
      await settle(t);
      expect(playing(0), isFalse);
      // and a pause while the list moves is the student's too
      await t.tap(box('C0'));
      await settle(t);
      expect(playing(0), isTrue);
      s.jumpTo(0);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(box('C0'));
      await settle(t);
      expect(playing(0), isFalse);
    });

    testWidgets('it starts when the list has been still for 250 ms, not before', (t) async {
      final s = await six(t);
      s.jumpTo(880);
      await t.pump(const Duration(milliseconds: 200));
      s.jumpTo(882);
      await t.pump(const Duration(milliseconds: 240));
      expect(_Player.all.length, 1);
      await t.pump(const Duration(milliseconds: 20));
      await t.pump();
      await t.pump();
      expect((_Player.all.length, _Player.live, _Player.most), (2, 1, 1));
      await settle(t);
      expect(playing(1), isTrue);
    });

    testWidgets('scrolled on while it is being opened: the poster, and it plays when the list is still', (t) async {
      final s = await six(t);
      final gate = _Player.gate = Completer<void>();
      s.jumpTo(880);
      await settle(t);
      expect(_Player.all.length, 2);
      expect(find.byType(VideoPlayer), findsNothing);
      unawaited(s.animateTo(900, duration: const Duration(seconds: 1), curve: Curves.linear));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      gate.complete();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      expect(playing(1), isFalse);
      expect(find.byType(VideoPlayer), findsNothing); // no flash: still the poster
      await t.pump(const Duration(milliseconds: 700));
      await settle(t);
      expect(playing(1), isTrue);
      expect(find.byType(VideoPlayer), findsOneWidget);
    });

    testWidgets('mobile data: a tap starts at once, even in a moving list', (t) async {
      wifi = false;
      final s = await six(t);
      s.jumpTo(5);
      await t.tap(box('C0'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(playing(0), isTrue);
      await settle(t);
    });
  });

  testWidgets('app in the background, or a sheet over the lesson: pause', (t) async {
    await pump(t, ListView(children: [view('A')]));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(t);
    expect(_Player.all.where((p) => p.value.isPlaying && !p.gone), isEmpty);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(t);
    expect(_Player.all.last.value.isPlaying, isTrue);
    showModalBottomSheet<void>(context: t.element(box('A')), builder: (_) => const Text('sheet')).ignore();
    await settle(t);
    expect(_Player.all.last.value.isPlaying, isFalse);
    Navigator.of(t.element(find.text('sheet'))).pop();
    await settle(t);
    expect(_Player.all.last.value.isPlaying, isTrue);
  });

  testWidgets('one player at a time; a tap takes it', (t) async {
    await pump(t, ListView(children: [view('A'), view('B'), view('C')]));
    expect(_Player.all.length, 1);
    await t.tap(box('B'));
    await settle(t);
    expect(_Player.all.last.path, contains('SVT-B_'));
    expect(_Player.all.last.value.isPlaying, isTrue);
    expect(_Player.live, 1);
    expect(_Player.most, 1);
  });

  testWidgets('mobile data: the poster and the size; the clip only on a tap', (t) async {
    wifi = false;
    await pump(t, ListView(children: [view('A')]));
    expect(_Player.all, isEmpty);
    expect(files.fetched, ['lesson-clips/svt/SVT-A.jpg?v=1a2b3c4d']);
    expect(find.text('586 KB'), findsOneWidget);
    await t.tap(box('A'));
    await settle(t);
    expect(playing(0), isTrue);
    expect(find.text('586 KB'), findsNothing);
  });

  testWidgets('many clips: only the near posters are in memory, no clip is fetched before it is seen', (t) async {
    // like the lesson page: everything built at once, nothing recycled
    await pump(t, SingleChildScrollView(child: Column(children: [
      for (var i = 0; i < 6; i++) ...[view('C$i'), const SizedBox(height: 1800)],
    ])));
    int shown() => find.byKey(const ValueKey('clip-poster'), skipOffstage: false).evaluate().length;
    final cache = PaintingBinding.instance.imageCache;
    expect(shown(), 1);
    expect(files.fetched, ['lesson-clips/svt/SVT-C0.jpg?v=1a2b3c4d', 'lesson-clips/svt/SVT-C0.mp4?v=1a2b3c4d']);
    final s = t.state<ScrollableState>(find.byType(Scrollable)).position;
    for (var i = 1; i < 6; i++) {
      s.jumpTo((1980.0 * i).clamp(0, s.maxScrollExtent));
      await settle(t);
      expect(shown(), 1, reason: 'clip $i');
      expect(cache.liveImageCount + cache.currentSize, lessThanOrEqualTo(2));
      expect(_Player.live, 1);
    }
    s.jumpTo(0);
    await settle(t);
    expect(shown(), 1); // back again
    expect(_Player.most, 1);
    await t.pumpWidget(const SizedBox());
    await settle(t);
    expect(_Player.live, 0); // the lesson is closed
  });

  testWidgets('a cheap phone (lite look): the poster shows on mobile data too', (t) async {
    wifi = false;
    await pump(t, ListView(children: [view('A')]), lite: true);
    expect(find.byKey(const ValueKey('clip-poster')), findsOneWidget);
    expect(_Player.all, isEmpty);
  });

  testWidgets('watched before: plays by itself with no internet', (t) async {
    wifi = false;
    files
      ..offline = true
      ..saved.addAll([clip('A').videoFile, clip('A').posterFile]);
    await pump(t, ListView(children: [view('A')]));
    expect(playing(0), isTrue);
    expect(files.fetched, isEmpty);
  });

  testWidgets('reduce motion: only on a tap, and once through', (t) async {
    await pump(t, ListView(children: [view('A')]), still: true);
    expect(_Player.all, isEmpty);
    await t.tap(box('A'));
    await settle(t);
    expect((playing(0), _Player.all.single.looping), (true, false));
  });

  testWidgets('the phone cannot play it, or no internet: the poster stays, no error', (t) async {
    _Player.broken = true;
    await pump(t, ListView(children: [view('A')]));
    expect(find.byKey(const ValueKey('clip-poster')), findsOneWidget);
    expect(_Player.live, 0);
    expect(_Player.all.length, 1); // not tried again and again
    expect(events, ['A shown']);
    expect(t.takeException(), isNull);
  });

  testWidgets('screen readers: what it is, what it shows, what a tap does', (t) async {
    final h = t.ensureSemantics();
    await pump(t, ListView(children: [view('A')]));
    expect(
      t.getSemantics(box('A')),
      isSemantics(label: 'مقطع قصير بلا صوت، الخلية', hint: 'إيقاف مؤقت', isButton: true, hasTapAction: true),
    );
    h.dispose();
  });

  group('in the lesson reader', () {
    const blocks = 12;
    Map<String, dynamic> lesson() {
      final l = v2Lesson(900001);
      l['i18n'] = {
        'en': {
          'title': 'Lesson',
          'summary': 's',
          'blocks': [
            for (var i = 0; i < blocks; i++) {'id': 'b$i', 'type': 'paragraph', 'content': 'Block $i ${'word ' * 60}'},
          ],
        },
      };
      return l;
    }

    Future<AppDatabase> open(WidgetTester t, {required bool on, String? body, String? resume, Future<String?> Function()? fetch}) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      await t.runAsync(() async {
        await BundleImporter(db).importLesson(-3001, lesson());
        if (body != null) {
          await db.into(db.keyValues).insert(KeyValuesCompanion.insert(name: 'clips:placements', value: body));
        }
        if (resume != null) {
          await db
              .into(db.readingPositions)
              .insert(ReadingPositionsCompanion.insert(
                lessonId: const Value(900001), blockId: resume, progress: 0.6, updatedAt: DateTime(2027)));
        }
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sharedPrefsProvider.overrideWithValue(prefs),
            isSignedInProvider.overrideWithValue(true),
            connectivityProvider.overrideWith((ref) => Stream.value(fetch != null)),
            clipPlacementsFetchProvider.overrideWithValue(fetch ?? () async => null),
            packageInfoProvider.overrideWith((ref) async => null),
            lessonClipsOnProvider.overrideWithValue(on),
            clipFilesProvider.overrideWithValue(files),
            clipAutoDataProvider.overrideWithValue(() async => wifi),
            clipControllerFactoryProvider.overrideWithValue(_Player.new),
          ],
          child: MaterialApp(
            theme: AppTheme.dark,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const LessonReaderPage(moduleId: 3001, lessonId: 900001),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      return db;
    }

    Future<void> close(WidgetTester t, AppDatabase db) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
      await t.runAsync(db.close);
    }

    final body = placements(places: [place('SVT-C01', after: 'b0')]);

    testWidgets('switch on: after its block; the lesson keeps its own blocks', (t) async {
      final db = await open(t, on: true, body: body);
      expect(box('SVT-C01'), findsOneWidget);
      final v = t.widget<LessonView>(find.byType(LessonView));
      expect([for (final b in v.blocks) b['id']], [for (var i = 0; i < blocks; i++) 'b$i']);
      await close(t, db);
    });

    testWidgets('switch off, or a malformed file: the lesson as before', (t) async {
      for (final (on, b) in [(false, body), (true, '{"v":1,"clips":'), (true, null)]) {
        final db = await open(t, on: on, body: b);
        expect(find.byType(LessonView), findsOneWidget);
        expect(find.byType(LessonClipView), findsNothing);
        expect(t.takeException(), isNull);
        await close(t, db);
      }
      expect(files.fetched, isEmpty);
    });

    testWidgets('switch just turned on, no file on the phone: the clip comes without reopening, nothing jumps', (t) async {
      final file = Completer<String?>();
      final db = await open(t, on: true, resume: 'b8', fetch: () => file.future);
      expect(find.byType(LessonClipView), findsNothing);
      final block = find.textContaining('Block 8', findRichText: true).first;
      final before = t.getTopLeft(block).dy;
      file.complete(body);
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(LessonClipView, skipOffstage: false), findsOneWidget);
      expect(t.getTopLeft(block).dy, closeTo(before, 1));
      await close(t, db);
    });

    testWidgets('reopened at the same block with and without the clip', (t) async {
      final tops = <double>[];
      for (final on in [false, true]) {
        final db = await open(t, on: on, body: body, resume: 'b8');
        await t.pump(const Duration(seconds: 1));
        tops.add(t.getTopLeft(find.textContaining('Block 8', findRichText: true).first).dy);
        await close(t, db);
      }
      expect(tops[1], closeTo(tops[0], 1));
    });
  });
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}
