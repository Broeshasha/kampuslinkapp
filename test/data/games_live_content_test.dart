// Worlds built from REAL published content, the same way the phone builds
// them (lessons filtered to the download languages -> importer -> duel
// pools -> buildGameModule). Skipped unless FHEMT_CDN_DIR points to a copy
// of files.kampus-link.com (v1/m/<module>/<version>-<token>/manifest.json +
// v1/b/*.json), e.g. a download of the live files or the content repo's
// _cdn_out. Prints the worlds per module and UI language.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/lang_filter.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/sync/sync_controller.dart' show contentLanguagesFor;

void main() {
  final root = Platform.environment['FHEMT_CDN_DIR'];
  final skip = root == null ? 'FHEMT_CDN_DIR not set' : null;

  Object? read(String path) =>
      jsonDecode(File('$root/$path').readAsStringSync());

  Future<int> worlds(int moduleId, String manifestPath, String ui) async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final m = read(manifestPath)! as Map;
      final langs = withLessonLanguages(
        contentLanguagesFor(ui: ui, bac: true),
        m['lessons'] as List,
      );
      final extras = read((m['extras'] as Map)['path'] as String)! as Map;
      await BundleImporter(db).importBundle({
        'module': {'id': moduleId, 'name': '$moduleId'},
        'version': m['version'],
        'languages': langs,
        'lessons': [
          for (final l in m['lessons'] as List)
            filterLesson(
              (read((l as Map)['path'] as String)! as Map).cast<String, dynamic>(),
              langs,
            ),
        ],
        'sets': extras['sets'] ?? const [],
        'glossary': const <Object?>[],
        'resources': const <Object?>[],
      });
      final store = DuelPoolStore(
        db: db,
        manifestPath: (_) => manifestPath,
        get: (url) async =>
            Uint8List.fromList(File('$root${url.path}').readAsBytesSync()),
      );
      expect(await store.refresh(moduleId), isTrue, reason: 'pools of $moduleId');
      final module = await buildGameModule(
        moduleId: moduleId,
        lang: ui,
        pools: await store.cached(moduleId),
        resolver: await PoolResolver.load(db, moduleId),
        lessonsDone: const {},
        seed: 1,
      );
      return module.worlds.length;
    } finally {
      await db.close();
    }
  }

  test('worlds per published module and UI language', () async {
    final out = StringBuffer();
    final dirs = Directory('$root/v1/m').listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in dirs) {
      final id = int.parse(d.uri.pathSegments.where((s) => s.isNotEmpty).last);
      final versions = d.listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final v in versions) {
        final mf = File('${v.path}/manifest.json');
        if (!mf.existsSync()) continue;
        final path = mf.path.substring(root!.length + 1).replaceAll(r'\', '/');
        final counts = [for (final ui in ['ar', 'fr', 'en']) await worlds(id, path, ui)];
        out.writeln('$id $path worlds ar/fr/en = ${counts.join('/')}');
      }
    }
    // ignore: avoid_print
    print(out);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
}
