// Content V2 from the CDN (+22): index -> manifest -> checked chapter files,
// with the old call as the way back.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/content/content_source.dart';
import 'package:kampuslink/data/content/content_v2.dart';
import 'package:kampuslink/data/content/content_v2_cdn.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'content_v2_study_test.dart' show v2Lesson, v2ModuleList;

const _manifestPath = 'v2/m/3003/4-0123456789abcdef/manifest.json';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('which call', () {
    test('the new index; an older server answers the old call, asked once', () async {
      final calls = <String>[];
      final call = contentV2CallOf((name, p) async {
        calls.add('$name $p');
        if (name == 'content_v2_index') throw const PostgrestException(message: 'no', code: 'PGRST202');
        return 'old';
      }, build: () async => 22);
      expect(await call(null, null), 'old');
      expect(await call(null, null), 'old');
      expect(await call(3003, 'chapter_01'), 'old');
      expect(calls, [
        'content_v2_index {p_build: 22}',
        'get_my_content_v2 {p_module: null, p_chapter: null}',
        'get_my_content_v2 {p_module: null, p_chapter: null}',
        'get_my_content_v2 {p_module: 3003, p_chapter: chapter_01}',
      ]);
    });

    test('no internet is not "an older server"', () async {
      var n = 0;
      final call = contentV2CallOf((name, p) async {
        n++;
        throw StateError('offline');
      }, build: () async => 22);
      await expectLater(call(null, null), throwsStateError);
      await expectLater(call(null, null), throwsStateError);
      expect(n, 2);
    });
  });

  group('chapters', () {
    late AppDatabase db;
    late Map<String, List<int>> cdn;
    late List<String> fetched, rpc;
    var tester = false, withPath = true;

    void publish({int rev = 4}) {
      final chapter = utf8.encode(jsonEncode({
        'enabled': true, 'module_id': 3003, 'rev': rev, 'chapter': 'chapter_01',
        'lessons': [v2Lesson(900001, title: 'From the CDN')], 'items': [], 'skills': [],
      }));
      final path = 'v2/b/${sha256.convert(chapter)}.json';
      cdn = {
        _manifestPath: utf8.encode(jsonEncode({
          'schema': 1, 'module_id': 3003, 'rev': rev,
          'chapters': {'chapter_01': {'path': path, 'bytes': chapter.length}},
        })),
        path: chapter,
      };
    }

    Future<Object?> call(int? m, String? ch) async {
      rpc.add('$m $ch');
      if (m == null) {
        final l = v2ModuleList(3003, 4, [('chapter_01', 1)]);
        l['tester'] = tester;
        if (withPath) ((l['modules'] as Map)['3003'] as Map)['cdn_path'] = _manifestPath;
        return l;
      }
      return {
        'enabled': true, 'module_id': m, 'rev': 4, 'chapter': ch,
        'lessons': [v2Lesson(900001, title: 'From the server')], 'items': [], 'skills': [],
      };
    }

    ContentV2Study study() => ContentV2Study(
      db,
      BundleImporter(db),
      call,
      cdn: ContentV2Cdn((url) async {
        final path = url.toString().substring(cdnBaseUrl.length);
        fetched.add(path);
        final b = cdn[path];
        if (b == null) throw CdnError('404 $path');
        return Uint8List.fromList(b);
      }),
    );

    Future<List<String>> stored() async => [
      for (final l in await db.select(db.lessons).get()) l.i18nJson,
    ];

    Future<void> prepare(ContentV2Study s) async {
      for (final m in await s.refreshModules()) {
        try {
          await s.prepare(m);
        } catch (_) {} // the chapter stays as it was
      }
    }

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      fetched = [];
      rpc = [];
      tester = false;
      withPath = true;
      publish();
    });
    tearDown(() => db.close());

    test('a path of another module or a strange path is no path', () {
      expect(v2CdnPath(_manifestPath, 3003), _manifestPath);
      for (final bad in [null, 7, '', 'https://evil.example/manifest.json', 'v2/m/3003/4-xyz/manifest.json', '../$_manifestPath']) {
        expect(v2CdnPath(bad, 3003), isNull, reason: '$bad');
      }
      expect(v2CdnPath(_manifestPath, 3004), isNull);
    });

    test('published: from the CDN, the database is asked for the list only', () async {
      await prepare(study());
      expect((await stored()).single, contains('From the CDN'));
      expect(rpc, ['null null']);
      expect(fetched.length, 2);
    });

    test('no path in the list: the old chapter call', () async {
      withPath = false;
      await prepare(study());
      expect((await stored()).single, contains('From the server'));
      expect(fetched, isEmpty);
    });

    test('a file that does not match its hash is never stored', () async {
      final path = cdn.keys.last;
      cdn[path] = [...utf8.encode('{"x":1}')];
      await prepare(study());
      expect(await stored(), isEmpty); // V1 shows
      expect(rpc, ['null null']);
    });

    test('CDN down: a tester gets the server copy, a student keeps what is there', () async {
      final good = cdn;
      cdn = {};
      await prepare(study());
      expect(await stored(), isEmpty);
      tester = true;
      await prepare(study());
      expect((await stored()).single, contains('From the server'));
      expect(good, isNotEmpty);
    });
  });
}
