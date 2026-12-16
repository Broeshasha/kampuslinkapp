// Subject pictures (founder 16 Dec, docs/claude/screens_art): Home, Study
// and Play on a phone (412x915) and a laptop (1366x768), French, with the
// Content V2 art manifest and its REAL pictures (local copies of the live
// files in C:\kampuslink-content\_cdn_out\v2\art). The REAL app (router,
// shell, fake servers: app_harness.dart). The same file made the BEFORE
// pictures (the build before this change, same manifest + pictures).
//
//   flutter test test_screens/subject_art_shots_test.dart --update-goldens \
//     --dart-define=SHOT_OUT=C:/kampuslink/docs/claude/screens_art/after
//
// No art folder on this PC = the test is skipped. Pictures only with
// --update-goldens; layout errors are printed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/content/content_source.dart' show cdnBaseUrl;
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/art_manifest.dart';

import 'app_harness.dart';
import 'responsive_shots_test.dart' show pumpShotScreen, sizeName;
import 'shot_env.dart';

const _sizes = [Size(412, 915), Size(1366, 768)];
const _cdnOut = 'C:/kampuslink-content/_cdn_out/';
final _manifestFile = File('${_cdnOut}v2/art/manifest.json');

final Map<String, Future<void> Function(WidgetTester t)> _screens = {
  'home': (t) async {},
  'study': (t) async {
    harnessRouter(t).go('/modules');
    await settleApp(t, n: 8);
  },
  'play': (t) async {
    harnessRouter(t).go('/play');
    await settleApp(t, n: 8);
  },
};

/// The picture files, read from the local copy (sync: no real IO waits in
/// the test clock).
Future<Uint8List?> _loader(String url) async {
  if (!url.startsWith(cdnBaseUrl)) return null;
  final f = File('$_cdnOut${url.substring(cdnBaseUrl.length)}');
  return f.existsSync() ? f.readAsBytesSync() : null;
}

/// Lets the pictures load and decode (real time for the image codec).
Future<void> _settlePictures(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await t.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(loadShotFonts);
  final out = shotDir('C:/kampuslink/docs/claude/screens_art/after');
  final problems = <String>[];
  final have = _manifestFile.existsSync();
  final manifest = have
      ? ArtManifest.fromJson(jsonDecode(_manifestFile.readAsStringSync()), v2: true)
      : ArtManifest.empty;
  for (final name in _screens.keys) {
    for (final size in _sizes) {
      final file = shotName('${name}_${sizeName(size)}');
      testWidgets('art shot $file', skip: !have, (t) async {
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
            ],
          );
          await _screens[name]!(t);
          await _settlePictures(t);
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
      'ART SHOTS: ${problems.isEmpty ? 'no layout errors' : '${problems.length} layout errors:\n  ${problems.join('\n  ')}'}',
    );
  });
}
