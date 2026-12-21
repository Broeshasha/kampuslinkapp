import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/render/lesson_image_cache.dart';

// 1x1 transparent PNG
final _png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196,
  137, 0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69, 78,
  68, 174, 66, 96, 130,
]);

const _url = 'https://files.kampus-link.com/img/chem/redox 1.png';

void main() {
  late Directory dir;
  late int calls;
  late bool online;
  late http.Response Function() answer;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lesson_img_test');
    calls = 0;
    online = true;
    answer = () => http.Response.bytes(_png, 200);
    LessonImageCache.clearMemory();
    LessonImageCache.folder = () async => dir;
    LessonImageCache.fetch = (u) async {
      calls++;
      if (!online) throw const SocketException('offline');
      return answer();
    };
  });

  tearDown(() {
    LessonImageCache.clearMemory();
    // Windows: a background refresh may still hold the file for a moment
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on FileSystemException {
      // the OS temp folder is cleaned later
    }
  });

  test('online: downloads once and saves the picture on the phone', () async {
    expect(await LessonImageCache.load(_url), _png);
    expect(await LessonImageCache.load(_url), _png);
    expect(calls, 1);
    expect(File('${dir.path}/${LessonImageCache.fileName(_url)}').existsSync(), isTrue);
  });

  test('offline after one online view (app restarted): the saved copy shows', () async {
    await LessonImageCache.load(_url);
    LessonImageCache.clearMemory(); // app closed and opened again
    online = false;
    expect(await LessonImageCache.load(_url), _png);
    expect(calls, 1); // fresh copy: not even asked
  });

  test('offline, never seen: null (old Image.network fallback), tried again later', () async {
    online = false;
    expect(await LessonImageCache.load(_url), isNull);
    online = true;
    expect(await LessonImageCache.load(_url), _png); // not stuck on the failure
  });

  test('server error or too big: nothing saved', () async {
    answer = () => http.Response('no', 404);
    expect(await LessonImageCache.load(_url), isNull);
    answer = () => http.Response.bytes(Uint8List(LessonImageCache.maxBytes + 1), 200);
    expect(await LessonImageCache.load(_url), isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('old copy (7+ days): shown at once, refreshed in the background', () async {
    await LessonImageCache.load(_url);
    final f = File('${dir.path}/${LessonImageCache.fileName(_url)}');
    f.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 8)));
    LessonImageCache.clearMemory();
    expect(await LessonImageCache.load(_url), _png);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(calls, 2);
  });

  test('size cap: oldest pictures go first, under the cap (50 MB / 25 MB lite)', () async {
    // 5 files of 100 bytes, oldest = f0
    for (var i = 0; i < 5; i++) {
      final f = File('${dir.path}/f$i.png')..writeAsBytesSync(Uint8List(100));
      f.setLastModifiedSync(DateTime(2026, 12, 1 + i));
    }
    expect(await LessonImageCache.sizeBytes(), 500);
    expect(await LessonImageCache.trim(300), 2);
    expect(File('${dir.path}/f0.png').existsSync(), isFalse);
    expect(File('${dir.path}/f1.png').existsSync(), isFalse);
    expect(File('${dir.path}/f4.png').existsSync(), isTrue);
    expect(await LessonImageCache.sizeBytes(), 300);
    expect(await LessonImageCache.trim(300), 0); // already under: nothing
    expect(LessonImageCache.capBytes, 50 * 1024 * 1024);
    expect(LessonImageCache.capBytesLite, 25 * 1024 * 1024);
  });

  test('Clear removes every saved picture; they come back when needed', () async {
    await LessonImageCache.load(_url);
    expect(await LessonImageCache.sizeBytes(), greaterThan(0));
    await LessonImageCache.clear();
    expect(await LessonImageCache.sizeBytes(), 0);
    expect(await LessonImageCache.load(_url), _png);
    expect(calls, 2);
  });

  test('file name: stable, safe, different links differ', () {
    final a = LessonImageCache.fileName(_url);
    expect(a, LessonImageCache.fileName(_url));
    expect(a, matches(RegExp(r'^[0-9a-f]{8}_[A-Za-z0-9._-]+$')));
    expect(a.endsWith('redox_201.png'), isTrue); // the space arrives as %20
    expect(LessonImageCache.fileName('$_url?v=2'), isNot(a));
  });

  testWidgets('widget offline with a saved copy: Image.memory, no network image', (tester) async {
    await tester.runAsync(() => LessonImageCache.load(_url));
    LessonImageCache.clearMemory();
    online = false;
    // real file reads: the widget must start and finish them outside the fake clock
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: CachedLessonImage(url: _url, height: 100, semanticLabel: 'redox')),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<MemoryImage>());
    expect(calls, 1);
  });

  testWidgets('widget offline, never seen: falls back to the network image (no crash)', (tester) async {
    online = false;
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: CachedLessonImage(url: _url, height: 100)),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<NetworkImage>());
  });
}
