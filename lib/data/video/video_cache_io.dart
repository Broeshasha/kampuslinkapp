import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/logging/logger.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import 'video_policy.dart';

/// The video disk cache: a tiny HTTP proxy on 127.0.0.1 (never reachable from
/// outside the phone). The player asks it for byte ranges; it answers from
/// the disk when it can and from the CDN otherwise.
///
/// One file per video: `<name>.part` is the first bytes in order (it grows
/// while the student watches: "played videos go into the cache"), renamed
/// `<name>.mp4` once complete; `<name>.len` keeps the full size. The 2nd-3rd
/// next videos get only their first seconds ([prefetchHead]) into the same
/// `.part` file. Least recently used files go first when the folder is over
/// [budget] (200 MB, 100 MB on a nearly full phone). Streaming only: the
/// student never gets a "download".
///
/// Safety (advisor 20 Dec): bound to 127.0.0.1 on a random port; every
/// address carries a random token made at each app start (`/v/<token>?p=…`),
/// anything else gets 403; it only ever fetches from our CDN host(s)
/// ([videoCdnHosts]).
class VideoCache {
  VideoCache({
    required this.budget,
    Future<Directory> Function()? dir,
    String? remoteBase,
    HttpClient? client,
    Set<String>? allowedHosts,
  }) : _dirOf = dir ?? _defaultDir,
       _remote = remoteBase ?? cdnBaseUrl,
       _hosts = allowedHosts ?? videoCdnHosts,
       _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15));

  /// The per-launch secret in every proxy address (32 hex characters).
  final String token = _newToken();
  final Set<String> _hosts;

  /// Bytes the folder may use (read each time: free space can change).
  final int Function() budget;
  final Future<Directory> Function() _dirOf;
  final String _remote;
  final HttpClient _client;

  Directory? _dir;
  Future<HttpServer>? _starting;
  HttpServer? _server;

  /// Files being written now (one writer per video).
  final _writing = <String>{};

  /// Files being read by the player now (never evicted).
  final _inUse = <String, int>{};

  static Future<Directory> _defaultDir() async =>
      Directory('${(await getApplicationCacheDirectory()).path}${Platform.pathSeparator}video');

  static String _newToken() {
    final r = math.Random.secure();
    return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// The CDN address of [cdnPath], or null when it is not on an allowed host.
  Uri? _remoteOf(String cdnPath) {
    final u = Uri.tryParse('$_remote$cdnPath');
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || !_hosts.contains(u.host)) return null;
    return u;
  }

  static String nameOf(String cdnPath) => sha1.convert(utf8.encode(cdnPath)).toString().substring(0, 24);

  static bool safePath(String p) =>
      p.isNotEmpty && p.length < 300 && !p.contains('..') && RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_./-]*$').hasMatch(p);

  Future<Directory> _folder() async {
    final d = _dir ??= await _dirOf();
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  Future<HttpServer> _start() => _starting ??= () async {
    try {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((r) => unawaited(_handle(r)), onError: (Object e) => appLog.warn('video cache: server $e'));
      return _server = s;
    } catch (_) {
      _starting = null;
      rethrow;
    }
  }();

  /// The address the player streams [cdnPath] from (the CDN itself when the
  /// proxy cannot start: streaming still works, only without the cache).
  Future<Uri> urlFor(String cdnPath) async {
    if (!safePath(cdnPath)) throw ArgumentError.value(cdnPath, 'cdnPath');
    final remote = _remoteOf(cdnPath);
    if (remote == null) throw ArgumentError.value(cdnPath, 'cdnPath', 'not on our CDN');
    try {
      final s = await _start();
      return Uri(scheme: 'http', host: '127.0.0.1', port: s.port, path: '/v/$token', queryParameters: {'p': cdnPath});
    } catch (e) {
      appLog.warn('video cache: no proxy ($e)');
      return remote;
    }
  }

  // ------------------------------------------------------------------ proxy

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final p = req.uri.queryParameters['p'];
    final ok = req.uri.path == '/v/$token' &&
        p != null &&
        safePath(p) &&
        _remoteOf(p) != null &&
        (req.method == 'GET' || req.method == 'HEAD');
    if (!ok) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return;
    }
    final name = nameOf(p);
    _inUse[name] = (_inUse[name] ?? 0) + 1;
    try {
      await _serve(req, p, name);
    } catch (e) {
      // usually the player closed the connection (a seek or the next video)
      try {
        res.statusCode = HttpStatus.badGateway;
        await res.close();
      } catch (_) {}
    } finally {
      final n = (_inUse[name] ?? 1) - 1;
      if (n <= 0) {
        _inUse.remove(name);
      } else {
        _inUse[name] = n;
      }
    }
  }

  Future<void> _serve(HttpRequest req, String p, String name) async {
    final res = req.response;
    final head = req.method == 'HEAD';
    final dir = await _folder();
    final full = File('${dir.path}/$name.mp4');
    final part = File('${dir.path}/$name.part');
    final lenF = File('${dir.path}/$name.len');
    final range = parseRange(req.headers.value(HttpHeaders.rangeHeader));
    final start = range?.$1 ?? 0;

    if (full.existsSync()) {
      final total = full.lengthSync();
      _touch(full);
      if (start >= total) return _unsatisfiable(res, total);
      final end = math.min(range?.$2 ?? total - 1, total - 1);
      _headers(res, range != null, start, end, total);
      if (!head) await res.addStream(full.openRead(start, end + 1));
      await res.close();
      return;
    }

    var total = _readLen(lenF);
    var prefix = part.existsSync() ? part.lengthSync() : 0;
    if (total == null && prefix > 0) {
      _delete(part); // a head without its size: start again
      prefix = 0;
    }
    if (total != null && start >= total) return _unsatisfiable(res, total);
    final wantEnd = range?.$2;
    if (total != null && start < prefix && (wantEnd ?? total - 1) < prefix) {
      final end = wantEnd ?? total - 1;
      _touch(part);
      _headers(res, range != null, start, end, total);
      if (!head) await res.addStream(part.openRead(start, end + 1));
      await res.close();
      return;
    }

    final netStart = start < prefix ? prefix : start;
    final rq = await _client.getUrl(_remoteOf(p)!);
    rq.headers.set(HttpHeaders.rangeHeader, 'bytes=$netStart-${wantEnd ?? ''}');
    final rs = await rq.close();
    var skip = 0;
    if (rs.statusCode == HttpStatus.partialContent) {
      final t = int.tryParse(rs.headers.value(HttpHeaders.contentRangeHeader)?.split('/').last ?? '');
      if (t != null) total = t;
    } else if (rs.statusCode == HttpStatus.ok) {
      if (rs.contentLength >= 0) total = rs.contentLength;
      skip = netStart; // the server ignored the range
    } else {
      await rs.drain<void>();
      if (rs.statusCode == HttpStatus.requestedRangeNotSatisfiable) return _unsatisfiable(res, total ?? prefix);
      res.statusCode = HttpStatus.badGateway;
      await res.close();
      return;
    }
    if (total == null) {
      // unknown size: pass through, no cache
      res.statusCode = HttpStatus.ok;
      res.headers.contentType = ContentType('video', 'mp4');
      if (!head) await res.addStream(rs);
      await res.close();
      return;
    }
    _writeLen(lenF, total);
    final end = wantEnd == null ? total - 1 : math.min(wantEnd, total - 1);
    _headers(res, range != null, start, end, total);
    if (head) {
      await rs.detachSocket().then((s) => s.destroy()).catchError((_) {});
      await res.close();
      return;
    }
    // keep the bytes when they continue the file in order
    IOSink? sink;
    if (netStart == prefix && !_writing.contains(name) && total <= budget()) {
      _writing.add(name);
      sink = part.openWrite(mode: FileMode.append);
    }
    var have = prefix;
    try {
      if (start < prefix) await res.addStream(part.openRead(start, prefix));
      await for (final chunk in rs) {
        var c = chunk;
        if (skip > 0) {
          if (c.length <= skip) {
            skip -= c.length;
            continue;
          }
          c = c.sublist(skip);
          skip = 0;
        }
        sink?.add(c);
        have += c.length;
        res.add(c);
        await res.flush(); // throws when the player has gone
      }
      await res.close();
    } finally {
      if (sink != null) {
        try {
          await sink.flush();
          await sink.close();
          if (have >= total && part.existsSync() && part.lengthSync() == total) {
            await part.rename(full.path);
          }
        } catch (e) {
          appLog.warn('video cache: write $e');
        }
        _writing.remove(name);
        unawaited(enforce());
      }
    }
  }

  void _headers(HttpResponse res, bool ranged, int start, int end, int total) {
    res.statusCode = ranged ? HttpStatus.partialContent : HttpStatus.ok;
    res.headers.contentType = ContentType('video', 'mp4');
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.contentLength = end - start + 1;
    if (ranged) res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
  }

  Future<void> _unsatisfiable(HttpResponse res, int total) async {
    res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
    res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
    await res.close();
  }

  // ------------------------------------------------------------------ head files

  /// The first [bytes] of [cdnPath] onto the disk (2nd-3rd next video).
  Future<void> prefetchHead(String cdnPath, int bytes) async {
    if (bytes <= 0 || !safePath(cdnPath)) return;
    final remote = _remoteOf(cdnPath);
    if (remote == null) return;
    final name = nameOf(cdnPath);
    if (_writing.contains(name)) return;
    final dir = await _folder();
    final full = File('${dir.path}/$name.mp4');
    final part = File('${dir.path}/$name.part');
    final lenF = File('${dir.path}/$name.len');
    if (full.existsSync()) return;
    var prefix = part.existsSync() ? part.lengthSync() : 0;
    if (_readLen(lenF) == null && prefix > 0) {
      _delete(part);
      prefix = 0;
    }
    if (prefix >= bytes) return;
    _writing.add(name);
    try {
      final rq = await _client.getUrl(remote);
      rq.headers.set(HttpHeaders.rangeHeader, 'bytes=$prefix-${bytes - 1}');
      final rs = await rq.close();
      int? total;
      if (rs.statusCode == HttpStatus.partialContent) {
        total = int.tryParse(rs.headers.value(HttpHeaders.contentRangeHeader)?.split('/').last ?? '');
      } else if (rs.statusCode == HttpStatus.ok && prefix == 0 && rs.contentLength >= 0) {
        total = rs.contentLength;
      }
      if (total == null) {
        await rs.drain<void>();
        return;
      }
      _writeLen(lenF, total);
      final sink = part.openWrite(mode: FileMode.append);
      var left = bytes - prefix;
      try {
        await for (final chunk in rs) {
          if (left <= 0) break;
          final c = chunk.length <= left ? chunk : chunk.sublist(0, left);
          sink.add(c);
          left -= c.length;
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (part.lengthSync() == total) await part.rename(full.path);
    } catch (e) {
      appLog.warn('video cache: head $e');
    } finally {
      _writing.remove(name);
      unawaited(enforce());
    }
  }

  // ------------------------------------------------------------------ LRU

  /// Removes least recently used videos until the folder fits the budget.
  Future<void> enforce() async {
    try {
      final dir = await _folder();
      final entries = <CacheEntry>[];
      for (final f in dir.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (!n.endsWith('.mp4') && !n.endsWith('.part')) continue;
        entries.add(CacheEntry(n.substring(0, n.lastIndexOf('.')), f.lengthSync(), f.lastModifiedSync().millisecondsSinceEpoch));
      }
      final keep = {..._inUse.keys, ..._writing};
      for (final n in lruEvictions(entries, budget(), keep: keep)) {
        for (final ext in const ['mp4', 'part', 'len']) {
          _delete(File('${dir.path}/$n.$ext'));
        }
      }
    } catch (e) {
      appLog.warn('video cache: enforce $e');
    }
  }

  Future<int> sizeBytes() async {
    try {
      final dir = await _folder();
      var n = 0;
      for (final f in dir.listSync().whereType<File>()) {
        n += f.lengthSync();
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// Settings -> "Clear video cache" (a video playing now keeps its file).
  Future<void> clear() async {
    try {
      final dir = await _folder();
      final keep = {..._inUse.keys, ..._writing};
      for (final f in dir.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        final base = n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;
        if (!keep.contains(base)) _delete(f);
      }
    } catch (e) {
      appLog.warn('video cache: clear $e');
    }
  }

  /// Waits until no file is being written or read (tests; at most [max]).
  Future<void> settle({Duration max = const Duration(seconds: 5)}) async {
    final end = DateTime.now().add(max);
    while ((_writing.isNotEmpty || _inUse.isNotEmpty) && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
    _starting = null;
    _client.close(force: true);
  }

  // ------------------------------------------------------------------ small helpers

  static void _touch(File f) {
    try {
      f.setLastModifiedSync(DateTime.now());
    } catch (_) {}
  }

  static void _delete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  static int? _readLen(File f) {
    try {
      return f.existsSync() ? int.tryParse(f.readAsStringSync().trim()) : null;
    } catch (_) {
      return null;
    }
  }

  static void _writeLen(File f, int total) {
    try {
      if (_readLen(f) != total) f.writeAsStringSync('$total');
    } catch (_) {}
  }
}

/// The only hosts the proxy fetches from: files.kampus-link.com, plus the new
/// domain when a build sets `--dart-define=FHEMT_CDN_HOST=<host>`.
final Set<String> videoCdnHosts = {
  Uri.parse(cdnBaseUrl).host,
  if (const String.fromEnvironment('FHEMT_CDN_HOST') case final h when h.isNotEmpty) h,
};

/// "bytes=10-" -> (10, null); "bytes=10-99" -> (10, 99); anything else
/// (no header, a suffix range "bytes=-500", several ranges) -> null = all.
(int, int?)? parseRange(String? h) {
  if (h == null) return null;
  final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(h.trim());
  if (m == null) return null;
  final s = int.parse(m[1]!);
  final e = m[2]!.isEmpty ? null : int.parse(m[2]!);
  if (e != null && e < s) return null;
  return (s, e);
}
