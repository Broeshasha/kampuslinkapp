// The autopilot takes drawings and long texts of a module out of the DATABASE
// (docs/claude/SLIM_LESSONS_DESIGN.md). What a phone shows for such a module.
// The server answers of SQL 250 / 252 for a slim module are copied here:
//   get_my_content_v2(module, chapter) -> {enabled: true, error: not_available}
//   get_module_manifest / get_lesson_bundle / get_practice -> content_on_cdn
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_source.dart';
import 'package:kampuslink/data/content/content_v2.dart' show V2Module;
import 'package:kampuslink/data/content/content_v2_cdn.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/sync/download_failure.dart';
import 'package:kampuslink/data/sync/module_downloader.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'content_v2_study_test.dart' show v2Lesson, v2ModuleList;

const _v2 = 'v2/m/3003/4-0123456789abcdef/manifest.json';
const _v1 = 'v1/m/3003/7-0123456789abcdef/manifest.json';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Map<String, List<int>> files;
  late List<String> asked;
  var cdnUp = true, online = true;

  Map<String, dynamic> file(String folder, Object json) {
    final b = utf8.encode(jsonEncode(json));
    final h = '${sha256.convert(b)}';
    files['$folder/b/$h.json'] = b;
    return {'path': '$folder/b/$h.json', 'sha256': h, 'bytes': b.length};
  }

  Future<Uint8List> get(Uri url) async {
    final b = files[url.toString().substring(cdnBaseUrl.length)];
    if (!online || !cdnUp || b == null) throw const CdnError('HTTP 503');
    return Uint8List.fromList(b);
  }

  Future<List<String>> texts() async => [for (final l in await db.select(db.lessons).get()) l.i18nJson];

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    files = {};
    asked = [];
    cdnUp = online = true;
  });
  tearDown(() => db.close());

  group('new lessons (V2)', () {
    var build22 = true, rev = 4, slim = true;

    Future<Object?> server(int? m, String? ch) async {
      asked.add('$m $ch');
      if (!online) throw StateError('offline');
      if (m == null) {
        final l = v2ModuleList(3003, rev, [('chapter_01', 1)])..['tester'] = false;
        if (build22) ((l['modules'] as Map)['3003'] as Map)['cdn_path'] = _v2;
        return l;
      }
      if (slim) return {'enabled': true, 'error': 'not_available'};
      return {
        'enabled': true, 'module_id': m, 'rev': rev, 'chapter': ch,
        'lessons': [v2Lesson(900001, title: 'Full lesson')], 'items': [], 'skills': [],
      };
    }

    // a new app start: nothing kept in memory, only what is stored
    Future<V2StudyModule?> open() async {
      final s = ContentV2Study(db, BundleImporter(db), server, cdn: build22 ? ContentV2Cdn(get) : null);
      List<V2Module> list;
      try {
        list = await s.refreshModules();
      } catch (_) {
        list = await s.cachedModules() ?? const [];
      }
      return list.isEmpty ? null : s.prepare(list.single);
    }

    setUp(() {
      build22 = slim = true;
      rev = 4;
      final c = file('v2', {
        'enabled': true, 'module_id': 3003, 'rev': 4, 'chapter': 'chapter_01',
        'lessons': [v2Lesson(900001, title: 'Full lesson')], 'items': [], 'skills': [],
      });
      files[_v2] = utf8.encode(jsonEncode({
        'schema': 1, 'module_id': 3003, 'rev': 4,
        'chapters': {'chapter_01': {'path': c['path'], 'bytes': c['bytes']}},
      }));
    });

    test('build 22, online: the full lesson, the database is not asked for it', () async {
      expect(await open(), isNotNull);
      expect((await texts()).single, contains('Full lesson'));
      expect(asked, ['null null']);
    });

    test('build 22, offline after the download: the lesson stays', () async {
      await open();
      online = false;
      expect(await open(), isNotNull);
      expect((await texts()).single, contains('Full lesson'));
    });

    test('build 22, Cloudflare down: the saved lesson stays; nothing saved = nothing shown, the next start works', () async {
      cdnUp = false;
      expect(await open(), isNull);
      expect(await texts(), isEmpty); // never an empty lesson
      expect(asked, ['null null']);
      cdnUp = true;
      expect(await open(), isNotNull);
      cdnUp = false;
      expect(await open(), isNotNull);
      expect((await texts()).single, contains('Full lesson'));
    });

    test('builds 18 to 21: a saved lesson stays, also when its revision is older', () async {
      build22 = slim = false;
      expect(await open(), isNotNull);
      slim = true;
      asked.clear();
      expect(await open(), isNotNull);
      expect(asked, ['null null']); // slimming does not raise the revision: not even asked again
      rev = 5;
      expect(await open(), isNotNull);
      expect((await texts()).single, contains('Full lesson'));
    });

    test('builds 18 to 21, never opened before: the old type shows, no empty lesson', () async {
      build22 = false;
      expect(await open(), isNull);
      expect(await texts(), isEmpty);
    });
  });

  group('old lessons (V1)', () {
    Never refused() => throw const PostgrestException(message: 'content_on_cdn: ...', code: 'P0001');

    Future<ModuleDownloadResult> download() {
      final s = ContentSource(
        remoteManifest: (m, l) async => refused(),
        remoteLesson: (id, l) async => refused(),
        remoteExtras: (m, l) async => {'glossary': const [], 'sets': const [], 'resources': const []},
        remotePractice: (m, c, l) async => refused(),
        remotePaper: (id, l) async => refused(),
        cdnGet: get,
        cdnPath: (m) => _v1,
        serverVersion: (m) async => 7,
        breaker: CdnBreaker(read: () => null, write: (_) {}),
      );
      return ModuleDownloader(
        db, BundleImporter(db),
        fetchManifest: s.fetchManifest, fetchLesson: s.fetchLesson, fetchExtras: s.fetchExtras,
        fetchBundle: (m, l) async => refused(), sleep: (_) async {},
      ).download(3003, const ['en']);
    }

    setUp(() async {
      await db.into(db.modules).insert(ModulesCompanion.insert(id: const Value(3003), name: 'SVT', serverVersion: const Value(7)));
      final l = file('v1', {...v2Lesson(11, title: 'Old lesson'), 'source_lang': 'ar', 'resources': const []});
      final x = file('v1', {'glossary': const [], 'sets': const []});
      files[_v1] = utf8.encode(jsonEncode({
        'schema': 1, 'module_id': 3003, 'module': {'id': 3003, 'name': 'SVT'}, 'version': 7,
        'lessons': [{'id': 11, 'position': 1, 'titles': {'en': 'x'}, 'rev': l['sha256'], ...l}],
        'extras': {'rev': x['sha256'], ...x}, 'practice': const [], 'exams': const [],
      }));
    });

    test('Cloudflare up: complete, although the database refuses', () async {
      final r = await download();
      expect(r.complete, isTrue);
      expect((await texts()).single, contains('Old lesson'));
    });

    test('Cloudflare down: a clean failure with "try again"; what is saved stays', () async {
      cdnUp = false;
      var r = await download();
      expect(r.failure?.kind, DownloadErrorKind.server);
      expect(r.failure?.transient, isTrue);
      expect(await texts(), isEmpty);
      cdnUp = true;
      expect((await download()).complete, isTrue);
      cdnUp = false;
      r = await download();
      expect(r.failure, isNotNull);
      expect((await texts()).single, contains('Old lesson'));
    });
  });
}
