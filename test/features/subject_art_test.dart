// Subject pictures (founder 16 Dec): the manifest helpers (chapters of a
// module, start chapter, lite files) and SubjectArt (fallback first, the
// picture when it is on the phone, slow rotation, still when animations
// are off). Test data only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/ui/fhemt/home/v2/app_art_scope.dart';
import 'package:kampuslink/ui/fhemt/home/v2/chapter_art.dart';
import 'package:kampuslink/ui/fhemt/home/v2/shelf_views.dart' show itemModule;
import 'package:kampuslink/ui/fhemt/home/v2/subject_art.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

/// A 1x1 PNG (the files are WebP on the CDN; any bytes do for these tests).
final png = Uint8List.fromList(base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
));

Map<String, Object> entry(String dir, String n) => {
  'square': 'v2/art/$dir/${n}_square_full.webp',
  'square_lite': 'v2/art/$dir/${n}_square_lite.webp',
  'wide': 'v2/art/$dir/${n}_wide_full.webp',
  'tall': 'v2/art/$dir/${n}_tall_full.webp',
  'tint': '#335577',
};

/// Like the live V2 manifest: both spellings of each chapter.
final manifest = ArtManifest.fromJson({
  'schema': 'fhemt-art-2',
  'chapters': {
    for (final n in [1, 2, 3]) ...{
      '3003-ch$n': entry('chem', 'c$n'),
      '3003-chapter_0$n': entry('chem', 'c$n'),
    },
    '3001-ch10': entry('svt', 's10'),
    '3001-ch2': entry('svt', 's2'),
    '3001-ch1': entry('svt', 's1'),
  },
}, v2: true);

const cdn = 'https://files.kampus-link.com/';

Widget app(Widget child, {bool reduce = false}) => MaterialApp(
  theme: FhemtTheme.light(),
  home: FhemtLook(forceReduceMotion: reduce, child: Scaffold(body: Center(child: child))),
);

void main() {
  group('manifest', () {
    test('chapters of a module: short keys only, in chapter order', () {
      expect(manifest.chaptersOf(3003), ['3003-ch1', '3003-ch2', '3003-ch3']);
      expect(manifest.chaptersOf(3001), ['3001-ch1', '3001-ch2', '3001-ch10']);
      expect(manifest.chaptersOf(3004), isEmpty);
    });

    test('rotation starts at the chapter the student is on (any spelling)', () {
      expect(manifest.rotationFor(3003, start: '3003-chapter_02'), ['3003-ch2', '3003-ch3', '3003-ch1']);
      expect(manifest.rotationFor(3003, start: '3003-ch3'), ['3003-ch3', '3003-ch1', '3003-ch2']);
      expect(manifest.rotationFor(3003), ['3003-ch1', '3003-ch2', '3003-ch3']);
      // unknown start: chapter 1
      expect(manifest.rotationFor(3003, start: '3003-ch9'), ['3003-ch1', '3003-ch2', '3003-ch3']);
    });

    test('keys, modules, lite files', () {
      expect(ArtManifest.shortKey('3003-chapter_02'), '3003-ch2');
      expect(ArtManifest.shortKey('3003-ch2'), '3003-ch2');
      expect(ArtManifest.shortKey('x'), 'x');
      expect(ArtManifest.moduleOf('3013-ch4'), 3013);
      expect(ArtManifest.moduleOf(null), isNull);
      final e = manifest['3003-ch1']!;
      expect(e.url(ArtShape.square, small: true), '${cdn}v2/art/chem/c1_square_lite.webp');
      expect(e.url(ArtShape.square), '${cdn}v2/art/chem/c1_square_full.webp');
      // no lite copy: the full one
      expect(e.url(ArtShape.wide, small: true), '${cdn}v2/art/chem/c1_wide_full.webp');
    });

    test('an outside address in a lite field is dropped', () {
      final m = ArtManifest.fromJson({
        'chapters': {
          '3003-ch1': {'square': 'v2/art/a.webp', 'square_lite': 'https://evil.example/a.webp'},
        },
      }, v2: true);
      expect(m['3003-ch1']!.lite, isEmpty);
    });

    test('the student modules by subject (first of each subject)', () {
      expect(AppArtScope.modulesOf([3003, 3013, 3004, 9999]), {
        FSubject.chemistry: 3003,
        FSubject.maths: 3004,
      });
    });

    test('which pictures a tile shows', () {
      final scope = ArtScope(
        manifest: manifest,
        modules: const {FSubject.chemistry: 3003},
        current: const {3003: '3003-ch2'},
        child: const SizedBox(),
      );
      // subject only: the student's module, from their current chapter
      expect(SubjectArt.keysFor(scope, subject: FSubject.chemistry), ['3003-ch2', '3003-ch3', '3003-ch1']);
      // a chapter given: it comes first
      expect(SubjectArt.keysFor(scope, chapterId: '3003-ch3'), ['3003-ch3', '3003-ch1', '3003-ch2']);
      // mixed (today's cards): one picture per module
      expect(SubjectArt.keysFor(scope, modules: [3001, 3003, 3004]), ['3001-ch1', '3003-ch2']);
      // subject with no art / no scope: none (the fallback tile)
      expect(SubjectArt.keysFor(scope, subject: FSubject.islamic), isEmpty);
      expect(SubjectArt.keysFor(null, subject: FSubject.chemistry), isEmpty);
    });

    test('the module of a Home item', () {
      ShelfItem it(String? route, [String? ch]) =>
          ShelfItem(id: 'x', title: 't', route: route, chapterId: ch);
      expect(itemModule(it('/reels?module=3003')), 3003);
      expect(itemModule(it('app:map:3002')), 3002);
      expect(itemModule(it('app:level', '3001-ch2')), 3001);
      expect(itemModule(it('/review')), isNull);
    });
  });

  group('SubjectArt', () {
    late List<String> asked;
    ArtLoader loader({bool none = false}) => (url) async {
      asked.add(url);
      return none ? null : png;
    };
    setUp(() {
      asked = [];
      SubjectArt.rotation = true;
    });

    Widget tile({ArtLoader? load, bool small = false}) => ArtScope(
      manifest: manifest,
      loader: load,
      child: SizedBox.square(
        dimension: 120,
        child: SubjectArt(subject: FSubject.chemistry, small: small),
      ),
    );

    testWidgets('no scope: the fallback tile, never blank', (t) async {
      await t.pumpWidget(app(const SizedBox.square(
        dimension: 120,
        child: SubjectArt(subject: FSubject.chemistry),
      )));
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
      expect(find.byIcon(FSubject.chemistry.icon), findsOneWidget);
    });

    testWidgets('fallback first, then the picture when the loader has it; only the shown + next are asked', (t) async {
      await t.pumpWidget(app(tile(load: loader())));
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsOneWidget);
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget); // still under it
      expect(asked, ['${cdn}v2/art/chem/c1_square_full.webp', '${cdn}v2/art/chem/c2_square_full.webp']);
    });

    testWidgets('small tiles take the lite file', (t) async {
      await t.pumpWidget(app(tile(load: loader(), small: true)));
      await t.pump();
      expect(asked.first, '${cdn}v2/art/chem/c1_square_lite.webp');
    });

    testWidgets('no picture on the phone: the fallback stays', (t) async {
      await t.pumpWidget(app(tile(load: loader(none: true))));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('art-fallback')), findsOneWidget);
      expect(find.byKey(const ValueKey('subject-art-none')), findsOneWidget);
    });

    testWidgets('slowly goes to the next chapter, and on round', (t) async {
      await t.pumpWidget(app(tile(load: loader())));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 5)); // one period (+ its small offset)
      await t.pump(const Duration(seconds: 1)); // the cross-fade
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c2_square_full.webp')), findsOneWidget);
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsNothing);
      // the one after next is asked for only now (memory: 2 at a time)
      expect(asked.last, '${cdn}v2/art/chem/c3_square_full.webp');
      await t.pumpWidget(const SizedBox()); // disposed: the timer stops
    });

    testWidgets('animations off: one still picture, no timer', (t) async {
      await t.pumpWidget(app(tile(load: loader()), reduce: true));
      await t.pump();
      await t.pump(const Duration(seconds: 12));
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsOneWidget);
      expect(asked.length, 2);
    });

    testWidgets('rotation switched off (screenshots): still', (t) async {
      SubjectArt.rotation = false;
      await t.pumpWidget(app(tile(load: loader())));
      await t.pump();
      await t.pump(const Duration(seconds: 12));
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsOneWidget);
      SubjectArt.rotation = true;
    });

    testWidgets('a hidden tab (TickerMode off) does not rotate', (t) async {
      await t.pumpWidget(app(TickerMode(enabled: false, child: tile(load: loader()))));
      await t.pump();
      await t.pump(const Duration(seconds: 12));
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsOneWidget);
    });

    testWidgets('right-to-left: still a picture, nothing overflows', (t) async {
      await t.pumpWidget(app(Directionality(textDirection: TextDirection.rtl, child: tile(load: loader()))));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.byKey(ValueKey('subject-art:${cdn}v2/art/chem/c1_square_full.webp')), findsOneWidget);
    });
  });
}
