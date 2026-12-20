import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/video/video_cache_io.dart';

/// A fake CDN that answers byte ranges (like R2) and counts the bytes it sends.
class FakeCdn {
  FakeCdn(this.files);
  final Map<String, Uint8List> files;
  late HttpServer server;
  var sent = 0;
  var requests = 0;

  Future<String> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests++;
      final body = files[req.uri.path.substring(1)];
      if (body == null) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final r = parseRange(req.headers.value('range'));
      final s = r?.$1 ?? 0;
      final e = math.min(r?.$2 ?? body.length - 1, body.length - 1);
      if (r != null) {
        req.response.statusCode = 206;
        req.response.headers.set('content-range', 'bytes $s-$e/${body.length}');
      }
      req.response.contentLength = e - s + 1;
      sent += e - s + 1;
      req.response.add(body.sublist(s, e + 1));
      await req.response.close();
    });
    return 'http://127.0.0.1:${server.port}/';
  }
}

Uint8List bytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) i % 251]);

Future<int> status(Uri url) async {
  final c = HttpClient();
  final rs = await (await c.getUrl(url)).close();
  await rs.drain<void>();
  c.close();
  return rs.statusCode;
}

Future<List<int>> get(Uri url, {String? range}) async {
  final c = HttpClient();
  final rq = await c.getUrl(url);
  if (range != null) rq.headers.set('range', range);
  final rs = await rq.close();
  final out = <int>[];
  await for (final b in rs) {
    out.addAll(b);
  }
  c.close();
  return out;
}

void main() {
  late Directory dir;
  late FakeCdn cdn;
  late VideoCache cache;
  var budget = 10 * 1024 * 1024;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vcache');
    cdn = FakeCdn({'v/a.mp4': bytes(300000), 'v/b.mp4': bytes(200000), 'v/c.mp4': bytes(200000)});
    final base = await cdn.start();
    budget = 10 * 1024 * 1024;
    cache = VideoCache(budget: () => budget, dir: () async => dir, remoteBase: base, allowedHosts: {'127.0.0.1'});
  });

  tearDown(() async {
    await cache.settle();
    await cache.close();
    await cdn.server.close(force: true);
    await dir.delete(recursive: true);
  });

  File file(String path, String ext) => File('${dir.path}/${VideoCache.nameOf(path)}.$ext');

  test('range parse', () {
    expect(parseRange('bytes=0-'), (0, null));
    expect(parseRange('bytes=10-99'), (10, 99));
    expect(parseRange('bytes=-500'), isNull);
    expect(parseRange('bytes=9-1'), isNull);
    expect(parseRange(null), isNull);
  });

  test('a played video goes into the cache, the second play costs no network', () async {
    final url = await cache.urlFor('v/a.mp4');
    expect(url.host, '127.0.0.1');
    final first = await get(url);
    expect(first, bytes(300000));
    await cache.settle();
    expect(file('v/a.mp4', 'mp4').existsSync(), isTrue);
    final sentBefore = cdn.sent;
    final again = await get(url, range: 'bytes=1000-1999');
    expect(again, bytes(300000).sublist(1000, 2000));
    expect(cdn.sent, sentBefore);
  });

  test('head file: first seconds on disk, the rest continues it in order', () async {
    await cache.prefetchHead('v/b.mp4', 50000);
    expect(file('v/b.mp4', 'part').lengthSync(), 50000);
    expect(cdn.sent, 50000);
    final url = await cache.urlFor('v/b.mp4');
    // inside the head: no network at all
    expect(await get(url, range: 'bytes=0-9999'), bytes(200000).sublist(0, 10000));
    expect(cdn.sent, 50000);
    // the whole file: only the missing part comes from the CDN
    expect(await get(url, range: 'bytes=0-'), bytes(200000));
    expect(cdn.sent, 200000);
    await cache.settle();
    expect(file('v/b.mp4', 'mp4').existsSync(), isTrue);
  });

  test('a seek forward is streamed but not kept (the file stays in order)', () async {
    final url = await cache.urlFor('v/c.mp4');
    expect(await get(url, range: 'bytes=100000-100999'), bytes(200000).sublist(100000, 101000));
    await cache.settle();
    expect(file('v/c.mp4', 'part').existsSync(), isFalse);
    expect(file('v/c.mp4', 'mp4').existsSync(), isFalse);
  });

  test('LRU: over the budget, the oldest video goes', () async {
    budget = 450000;
    await get(await cache.urlFor('v/a.mp4'));
    await cache.settle();
    file('v/a.mp4', 'mp4').setLastModifiedSync(DateTime(2020));
    await get(await cache.urlFor('v/b.mp4'));
    await cache.settle();
    await cache.enforce();
    expect(file('v/a.mp4', 'mp4').existsSync(), isFalse);
    expect(file('v/b.mp4', 'mp4').existsSync(), isTrue);
    expect(await cache.sizeBytes(), lessThanOrEqualTo(450000));
  });

  test('clear empties the folder; bad paths are refused', () async {
    await get(await cache.urlFor('v/a.mp4'));
    await cache.settle();
    expect(await cache.sizeBytes(), greaterThan(0));
    await cache.clear();
    expect(await cache.sizeBytes(), 0);
    expect(() => cache.urlFor('../x'), throwsArgumentError);
    expect(() => cache.urlFor('https://evil/x'), throwsArgumentError);
  });

  test('safety: random token per launch; wrong / missing token = 403; nothing for other hosts', () async {
    final url = await cache.urlFor('v/a.mp4');
    expect(url.path, '/v/${cache.token}');
    expect(cache.token, matches(RegExp(r'^[0-9a-f]{32}$')));
    final other = VideoCache(budget: () => 0, remoteBase: 'http://127.0.0.1:1/', allowedHosts: {'127.0.0.1'});
    expect(other.token, isNot(cache.token));
    await other.close();
    final sent = cdn.requests;
    expect(await status(url.replace(path: '/v/0123456789abcdef0123456789abcdef')), 403);
    expect(await status(url.replace(path: '/v')), 403);
    expect(await status(url.replace(path: '/x/${cache.token}')), 403);
    expect(await status(url.replace(queryParameters: {'p': '../etc/passwd'})), 403);
    expect(cdn.requests, sent); // nothing reached the CDN
    expect(await status(url), 200);
    // the real app only fetches from files.kampus-link.com (+ FHEMT_CDN_HOST)
    final prod = VideoCache(budget: () => 0, remoteBase: 'https://evil.example/', dir: () async => dir);
    expect(() => prod.urlFor('v/a.mp4'), throwsArgumentError);
    await prod.prefetchHead('v/a.mp4', 1000); // silently nothing
    await prod.close();
    expect(videoCdnHosts, contains('files.kampus-link.com'));
  });
}
