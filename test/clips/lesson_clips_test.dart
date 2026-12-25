// Lesson clips (+22), without widgets: the placement file, the saved files,
// the per-clip totals.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/clips/clip_counts.dart';
import 'package:kampuslink/data/clips/clip_files.dart';
import 'package:kampuslink/data/clips/clip_files_io.dart' as io;
import 'package:kampuslink/data/clips/clip_providers.dart';
import 'package:kampuslink/data/clips/lesson_clips.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_v2_study_test.dart' show v2Lesson;

Map<String, Object?> clipJson(String id, {String hash = '1a2b3c4d'}) => {
  'video': 'lesson-clips/svt/$id.mp4',
  'poster': 'lesson-clips/svt/$id.jpg',
  'bytes': 600000,
  'duration_s': 14,
  'hash': hash,
  'labels_ar': ['الخلية'],
};

Map<String, Object?> place(String clip, {int module = 3001, String chapter = 'chapter_01', String after = 'b1', List<String>? where, List<String> refs = const ['q_001']}) => {
  'clip': clip, 'module': module, 'chapter': chapter, 'section': 'sec_1', 'after': after, 'in': where ?? ['v1', 'v2'], 'q_refs': refs,
};

String placements({Map<String, Object?>? clips, List<Object?>? places, int min = 22}) => jsonEncode({
  'v': 1,
  'min_build': min,
  'clips': clips ?? {'SVT-C01': clipJson('SVT-C01')},
  'places': places ?? [place('SVT-C01')],
});

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the placement file', () {
    Map<String, List<ClipPlace>> at(ClipPlacements p, {int module = 3001, String? chapter = 'chapter_01', int? number, List<String> ids = const ['b0', 'b1', 'b2']}) =>
        p.forLesson(storedModule: module, chapterRef: chapter, chapterNumber: number, blockIds: ids);

    test('right after its block, in V1 and V2 lessons of that chapter only', () {
      final p = ClipPlacements.parse(placements(), build: 22);
      expect(at(p)['b1']!.single.clip.id, 'SVT-C01');
      expect(at(p, module: -3001).keys, ['b1']); // Content V2
      expect(at(p, chapter: null, number: 1).keys, ['b1']); // V1 knows the number only
      expect(at(p, chapter: 'chapter_02'), isEmpty);
      expect(at(p, module: 3002), isEmpty);
      expect(at(p, chapter: null), isEmpty);
      expect(at(p, ids: ['b0', 'b2']), isEmpty); // the block is not in this lesson
      final v2 = ClipPlacements.parse(placements(places: [place('SVT-C01', where: ['v2'])]), build: 22);
      expect(at(v2), isEmpty);
      expect(at(v2, module: -3001), isNotEmpty);
    });

    test('the version is in every address and file name', () {
      final c = ClipPlacements.parse(placements(), build: 22).clips.single;
      expect(c.videoUrl, 'lesson-clips/svt/SVT-C01.mp4?v=1a2b3c4d');
      expect(c.posterUrl, 'lesson-clips/svt/SVT-C01.jpg?v=1a2b3c4d');
      expect((c.videoFile, c.posterFile), ('SVT-C01_1a2b3c4d.mp4', 'SVT-C01_1a2b3c4d.jpg'));
    });

    test('an older build, or anything strange = no clip, never an error', () {
      expect(ClipPlacements.parse(placements(min: 23), build: 22).places, isEmpty);
      for (final bad in [
        null, '', 'not json', '[]', '{}', '{"v":2,"clips":{},"places":[]}', '{"v":1,"clips":[],"places":{}}',
        placements(clips: {'SVT-C01': 7}),
        placements(places: [null, 3, {'clip': 'x'}, place('unknown')]),
        placements(clips: {'SVT-C01': {...clipJson('SVT-C01'), 'video': 'https://evil.example/a.mp4'}}),
        placements(clips: {'SVT-C01': {...clipJson('SVT-C01'), 'video': 'lesson-clips/../x.mp4'}}),
        placements(clips: {'SVT-C01': {...clipJson('SVT-C01'), 'hash': '../..'}}),
        placements(clips: {'SVT-C01': {...clipJson('SVT-C01'), 'bytes': maxClipBytes + 1}}),
      ]) {
        expect(ClipPlacements.parse(bad, build: 22).places, isEmpty, reason: '$bad');
      }
      // one bad entry does not take the good ones with it
      final p = ClipPlacements.parse(
        placements(clips: {'SVT-C01': clipJson('SVT-C01'), 'BAD': null}, places: [place('BAD'), place('SVT-C01')]), build: 22);
      expect(p.places.single.clip.id, 'SVT-C01');
    });
  });

  group('on the phone', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    late Directory dir;
    late List<String> asked;
    late List<String> files;
    var on = true, online = true, line = true;
    String? body;
    var now = DateTime(2027, 1, 10, 12);

    LessonClips clips() => LessonClips(
      db: db,
      prefs: prefs,
      files: ClipFiles(
        folder: () async => dir,
        fetch: (url, max) async {
          files.add(url);
          return line ? Uint8List(url.contains('.mp4') ? 1000 : 10) : null;
        },
      ),
      fetch: () async {
        asked.add('file');
        return body;
      },
      on: () => on,
      online: () => online,
      build: () async => 22,
      now: () => now,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
      dir = await Directory.systemTemp.createTemp('clips');
      asked = [];
      files = [];
      on = online = line = true;
      body = placements();
      now = DateTime(2027, 1, 10, 12);
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true).then((_) {}, onError: (_) {});
    });

    test('switch off: no request, no clip, nothing saved', () async {
      on = false;
      final c = clips();
      expect(await c.refresh(force: true), isFalse);
      expect((await c.saved()).places, isEmpty);
      expect(await c.offlineBytes(), 0);
      await c.saveOffline();
      expect([...asked, ...files], isEmpty);
    });

    test('read at most every 6 hours, kept offline and after a restart', () async {
      expect(await clips().refresh(), isTrue);
      expect(await clips().refresh(), isFalse);
      expect(asked.length, 1);
      online = false;
      expect((await clips().saved()).places.length, 1);
      now = now.add(const Duration(hours: 7));
      expect(await clips().refresh(), isFalse); // no internet: not even tried
      online = true;
      await clips().refresh();
      expect(asked.length, 2);
    });

    test('a broken new file never replaces the good one', () async {
      await clips().refresh();
      for (final bad in [null, '<html>', '{"v":1}']) {
        body = bad;
        now = now.add(const Duration(hours: 7));
        await clips().refresh();
        expect((await clips().saved()).places.length, 1, reason: '$bad');
      }
    });

    test('offline: posters + clips of the stored lessons only; old versions go', () async {
      await BundleImporter(db).importLesson(-3001, v2Lesson(900001));
      body = placements(
        clips: {for (final id in ['A', 'B']) id: clipJson(id)},
        places: [place('A'), place('B', module: 3009)],
      );
      final c = clips();
      expect(await c.offlineBytes(), greaterThan(600000));
      await c.saveOffline();
      expect(files, ['lesson-clips/svt/A.jpg?v=1a2b3c4d', 'lesson-clips/svt/A.mp4?v=1a2b3c4d']);
      expect(await c.offlineBytes(), 0);
      final a = (await c.saved()).clips.first;
      line = false; // no internet: from the phone
      expect(await c.files.video(a), endsWith('A_1a2b3c4d.mp4'));
      expect(await c.files.poster(a), isNotNull);
      // a new version of the clip
      body = placements(clips: {'A': clipJson('A', hash: 'ffff0000')}, places: [place('A')]);
      await c.refresh(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(dir.listSync(), isEmpty);
      await expectLater(c.saveOffline(), throwsStateError); // told to the offline sheet
    });

    test('one subject downloaded: its clips on Wi-Fi, nothing on mobile data', () async {
      await BundleImporter(db).importLesson(3001, v2Lesson(5));
      await clips().refresh();
      await clips().saveWithModule(3001, () async => false);
      expect(files, isEmpty);
      await clips().saveWithModule(3001, () async => true);
      expect(files.length, 2);
    });

    test('the folder stays under its limit, oldest first', () async {
      final f = io.ClipFiles(folder: () async => dir);
      for (final (i, n) in ['old', 'mid', 'new'].indexed) {
        final x = File('${dir.path}/$n')..writeAsBytesSync(List.filled(100, 1));
        x.setLastModifiedSync(DateTime(2026, 1, 1 + i));
      }
      await f.trim(max: 200);
      expect([for (final e in dir.listSync()) e.uri.pathSegments.last]..sort(), ['mid', 'new']);
      expect(await f.sizeBytes(), 200);
      expect(io.ClipFiles.capFor(500 * 1024 * 1024), io.ClipFiles.capBytesSmall);
    });
  });

  group('totals', () {
    late SharedPreferences prefs;
    var now = DateTime(2027, 1, 10, 12);
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      now = DateTime(2027, 1, 10, 12);
    });

    test('questions count only after the clip, once each; finished once', () {
      final c = ClipCounts(prefs, now: () => now);
      c.answered(5, 'q_001', right: true); // before the clip
      c.finished(5);
      expect(c.totals, isEmpty);
      c.shown(5, 'A', {'q_001', 'q_002'});
      c.played('A');
      c.replayed('A');
      c.answered(5, 'q_001', right: false);
      c.answered(5, 'q_001', right: true); // not the first answer
      c.answered(5, 'q_002', right: true);
      c.answered(5, 'q_009', right: true); // another section
      c.answered(6, 'q_001', right: true); // another lesson
      c.answered(5, null, right: true); // V1: no name on the phone
      c.finished(5);
      c.finished(5);
      expect(c.totals['A'], {'shown': 1, 'played': 1, 'replayed': 1, 'finished': 1, 'q_total': 2, 'q_right': 1});
    });

    test('sent once a day, no student or lesson in it, cleared only after ok', () async {
      final c = ClipCounts(prefs, now: () => now);
      c.shown(5, 'A', {'q_001'});
      Object? answer = StateError('PGRST202');
      final sent = <Map<String, dynamic>>[];
      Future<Object?> rpc(String name, Map<String, dynamic> p) async {
        expect(name, 'lesson_clip_counts');
        sent.add(p);
        final a = answer;
        if (a is Error) throw a;
        return a;
      }

      expect(await c.maybeSend(rpc, null), isFalse);
      expect(await c.maybeSend(rpc, 22), isFalse); // no function yet: kept
      expect(c.totals['A']!['shown'], 1);
      expect(await c.maybeSend(rpc, 22), isFalse);
      expect(sent.length, 1); // not hammered
      now = now.add(const Duration(hours: 7));
      answer = {'ok': true};
      expect(await c.maybeSend(rpc, 22), isTrue);
      expect(sent.last, {
        'p_build': 22,
        'p_rows': [
          {'clip': 'A', 'shown': 1, 'played': 0, 'replayed': 0, 'finished': 0, 'q_total': 0, 'q_right': 0},
        ],
      });
      expect(c.totals, isEmpty);
      c.shown(5, 'A', {});
      expect(await c.maybeSend(rpc, 22), isFalse); // today is done
      now = now.add(const Duration(days: 1));
      expect(await c.maybeSend(rpc, 22), isTrue);
    });
  });
}
