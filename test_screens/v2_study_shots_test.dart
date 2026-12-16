// Content V2 inside Study (testers; docs/claude/V2_IN_STUDY.md,
// docs/claude/screens_v2study): the Study list, the V2 chemistry module page
// (chapter pictures) and a V2 lesson, on a phone (412x915) and a laptop
// (1366x768), French app. The REAL app (router, shell, fake servers:
// app_harness.dart) with a fake get_my_content_v2 answering REAL 3003 V2
// text (test_screens/fixtures/content_v2_3003.json, made from
// C:\kampuslink-content\v2\out\3003 by tools/import_v2.chapter_payload; most
// lessons trimmed to 2 blocks) and the real V2 pictures (local copies of
// C:\kampuslink-content\_cdn_out\v2\art).
//
//   flutter test test_screens/v2_study_shots_test.dart --update-goldens \
//     --dart-define=SHOT_OUT=C:/kampuslink/docs/claude/screens_v2study
//
// No art folder on this PC = the pictures fall back to their tiles. Pictures
// only with --update-goldens; layout errors are printed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_source.dart' show cdnBaseUrl;
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/art_manifest.dart';

import 'app_harness.dart';
import 'responsive_shots_test.dart' show pumpShotScreen, sizeName;
import 'shot_env.dart';

const _sizes = [Size(412, 915), Size(1366, 768)];
const _cdnOut = 'C:/kampuslink-content/_cdn_out/';
final _manifestFile = File('${_cdnOut}v2/art/manifest.json');
final _fixture = File('test_screens/fixtures/content_v2_3003.json');
const _chem = 3003;

Future<Uint8List?> _loader(String url) async {
  if (!url.startsWith(cdnBaseUrl)) return null;
  final f = File('$_cdnOut${url.substring(cdnBaseUrl.length)}');
  return f.existsSync() ? f.readAsBytesSync() : null;
}

Future<void> _settlePictures(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await t.pump(const Duration(milliseconds: 300));
  }
}

/// get_my_content_v2 as the server answers a tester (SQL 141 shape).
ContentV2Call _fakeServer(Map<String, dynamic> fx) {
  final chapters = (fx['chapters'] as List).cast<Map<String, dynamic>>();
  return (module, chapter) async {
    if (module == null) {
      return {
        'enabled': true,
        'tester': true,
        'modules': {
          '$_chem': {
            'rev': 1,
            'state': 'live',
            'exams': false,
            'chapters': [
              for (final c in chapters)
                {
                  'ref': c['ref'],
                  'number': c['number'],
                  'title': c['title'],
                  'lessons': (c['lessons'] as List).length,
                },
            ],
          },
        },
      };
    }
    final c = chapters.firstWhere((c) => c['ref'] == chapter);
    return {
      'enabled': true,
      'module_id': module,
      'rev': 1,
      'chapter': chapter,
      'lessons': c['lessons'],
      'items': const [],
      'skills': const [],
    };
  };
}

/// Chemistry (3003) on the phone in V1: one old lesson (V1 Study shows it).
Future<void> _addChemV1(WidgetTester t, AppDatabase db) => t.runAsync(
  () => BundleImporter(db).importBundle({
    'schema_version': 2,
    'module': {'id': _chem, 'name': 'الكيمياء', 'semester': 1},
    'version': 1,
    'languages': ['ar'],
    'lessons': [
      {
        'id': 523,
        'position': 101,
        'unit': {'number': 1, 'title': 'V1'},
        'i18n': {
          'ar': {
            'title': 'V1',
            'blocks': [
              {'id': 'b1', 'type': 'paragraph', 'text': 'V1'},
            ],
          },
        },
      },
    ],
    'resources': const [],
    'glossary': const [],
  }),
);

final Map<String, Future<void> Function(WidgetTester t)> _screens = {
  'study_list': (t) async {
    harnessRouter(t).go('/modules');
    await settleApp(t, n: 8);
  },
  'module_v2': (t) async {
    harnessRouter(t).go('/modules/$_chem');
    await settleApp(t, n: 12);
  },
  'module_v2_ch2': (t) async {
    harnessRouter(t).go('/modules/$_chem');
    await settleApp(t, n: 12);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('v2-chapter-art-$_chem-2')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await settleApp(t, n: 4);
  },
  'lesson_v2': (t) async {
    // as a tester does: the module page first (stores the V2 lessons)
    harnessRouter(t).go('/modules/$_chem');
    await settleApp(t, n: 12);
    harnessRouter(t).go('/modules/$_chem/lesson/900001');
    await settleApp(t, n: 12);
  },
};

void main() {
  setUpAll(loadShotFonts);
  final out = shotDir('C:/kampuslink/docs/claude/screens_v2study');
  final problems = <String>[];
  final manifest = _manifestFile.existsSync()
      ? ArtManifest.fromJson(
          jsonDecode(_manifestFile.readAsStringSync()),
          v2: true,
        )
      : ArtManifest.empty;
  final fx =
      jsonDecode(_fixture.readAsStringSync()) as Map<String, dynamic>;
  for (final name in _screens.keys) {
    for (final size in _sizes) {
      final file = shotName('${name}_${sizeName(size)}');
      testWidgets('v2 study shot $file', (t) async {
        final errors = <String>[];
        final before = FlutterError.onError;
        FlutterError.onError = (d) =>
            errors.add(d.exceptionAsString().split('\n').first);
        try {
          final (
            AppDatabase db,
            Completer<Uint8List> hang,
          ) = await pumpShotScreen(
            t,
            'home',
            size,
            'fr',
            nbTonight: false,
            extra: [
              artManifestProvider.overrideWith((ref) async => manifest),
              artLoaderProvider.overrideWithValue(_loader),
              contentV2EnabledProvider.overrideWithValue(true),
              contentV2CallProvider.overrideWithValue(_fakeServer(fx)),
            ],
          );
          await _addChemV1(t, db);
          await _screens[name]!(t);
          await _settlePictures(t);
          if (name.startsWith('module_v2')) {
            expect(
              find.byKey(const ValueKey('v2-chapter-art-$_chem-1')).evaluate().isNotEmpty ||
                  find.byKey(const ValueKey('v2-chapter-art-$_chem-2')).evaluate().isNotEmpty,
              isTrue,
              reason: 'the V2 module page shows chapter pictures',
            );
          }
          if (autoUpdateGoldenFiles) {
            await expectLater(
              find.byType(MaterialApp).first,
              matchesGoldenFile('$out/$file.png'),
            );
          }
          await closeHarnessApp(t, db: db, hang: hang);
        } finally {
          FlutterError.onError = before;
        }
        for (final e in errors.toSet()) {
          problems.add('$file: $e');
        }
      });
    }
  }
  tearDownAll(() {
    // ignore: avoid_print
    print(
      'V2 STUDY SHOTS: ${problems.isEmpty ? 'no layout errors' : '${problems.length} layout errors:\n  ${problems.join('\n  ')}'}',
    );
  });
}
