import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/net/host_fallback.dart';
import '../catalog/catalog.dart' show catalogValueProvider;
import 'photo_prep.dart' show PreparedPhoto;
import 'social_api.dart';

/// The photos of the social features, through the Worker kl-media only
/// (backend/workers/kl-media). There is no address of a photo: the phone asks
/// with the student's login, up to 10 photos in ONE request, and keeps them
/// in the app's own cache.

@immutable
class PhotoRef {
  const PhotoRef(this.id, this.page, {this.thumb = false, this.kind = 'note'});
  final String id, kind;
  final int page;
  final bool thumb;

  String get file => '${kind}_${id}_${page}_${thumb ? 't' : 'f'}';
  Map<String, Object> toJson() => {'k': kind, 'id': id, 'p': page, 's': thumb ? 't' : 'f'};

  @override
  bool operator ==(Object other) => other is PhotoRef && other.file == file;
  @override
  int get hashCode => file.hashCode;
}

typedef MediaPost = Future<(int, Uint8List)> Function(Uri url, Map<String, String> headers, Uint8List body);

Future<(int, Uint8List)> _defaultPost(Uri url, Map<String, String> headers, Uint8List body) async {
  // sending the same photo twice is safe: same student, same page, same file
  final r = await HostFallback.send(url, (u) => http.post(u, headers: headers, body: body).timeout(const Duration(seconds: 40)));
  return (r.statusCode, r.bodyBytes);
}

/// [length of the JSON][JSON: sizes][photos...] -> photos (null = refused).
List<Uint8List?> unpackPhotos(Uint8List b) {
  final n = ByteData.sublistView(b).getUint32(0);
  final sizes = (jsonDecode(utf8.decode(b.sublist(4, 4 + n))) as List).cast<int>();
  var at = 4 + n;
  return [
    for (final s in sizes)
      if (s == 0) null else Uint8List.sublistView(b, at, at += s),
  ];
}

class MediaClient {
  MediaClient({
    required this.baseUrl,
    required this.token,
    required this.freshToken,
    required this.post,
    required this.cacheDir,
    this.maxCacheBytes = 60 * 1024 * 1024,
  });

  final String Function() baseUrl;
  final String? Function() token;
  final Future<String?> Function() freshToken;
  final MediaPost post;

  /// null = no cache (web, tests). One folder per account.
  final Future<Directory?> Function() cacheDir;
  final int maxCacheBytes;

  static const perRequest = 10;
  final _flying = <PhotoRef, Future<Uint8List?>>{};
  final _memory = <PhotoRef, Uint8List>{};

  void _keep(PhotoRef r, Uint8List b) {
    _memory.remove(r);
    _memory[r] = b;
    while (_memory.length > 40) {
      _memory.remove(_memory.keys.first);
    }
  }

  Future<File?> _file(PhotoRef r) async {
    try {
      final d = await cacheDir();
      return d == null ? null : File('${d.path}/${r.file}');
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _cached(PhotoRef r) async {
    final m = _memory[r];
    if (m != null) return m;
    try {
      final f = await _file(r);
      if (f == null || !await f.exists()) return null;
      final b = await f.readAsBytes();
      if (b.isEmpty) return null;
      _keep(r, b);
      return b;
    } catch (_) {
      return null;
    }
  }

  /// One photo (cache first). null = refused or offline.
  Future<Uint8List?> load(PhotoRef r) async => (await loadMany([r])).first;

  /// Several photos, in order; what is missing comes in one request per 10.
  Future<List<Uint8List?>> loadMany(List<PhotoRef> refs) {
    final ask = <PhotoRef, Completer<Uint8List?>>{};
    final out = [
      for (final r in refs)
        _flying[r] ??= (ask[r] = Completer<Uint8List?>()).future,
    ];
    if (ask.isNotEmpty) unawaited(_fetch(ask));
    return Future.wait(out);
  }

  Future<void> _fetch(Map<PhotoRef, Completer<Uint8List?>> ask) async {
    final missing = <PhotoRef>[];
    void done(PhotoRef r, Uint8List? b) {
      unawaited(_flying.remove(r));
      ask[r]!.complete(b);
    }

    for (final r in ask.keys) {
      final b = await _cached(r);
      b == null ? missing.add(r) : done(r, b);
    }
    for (var i = 0; i < missing.length; i += perRequest) {
      final part = missing.skip(i).take(perRequest).toList();
      List<Uint8List?> got = const [];
      try {
        final (code, body) = await _send(
          '/v1/read',
          Uint8List.fromList(utf8.encode(jsonEncode({'items': [for (final r in part) r.toJson()]}))),
        );
        if (code == 200) got = unpackPhotos(body);
      } catch (_) {
        // offline: the picture box shows «try again»
      }
      for (var k = 0; k < part.length; k++) {
        final b = k < got.length ? got[k] : null;
        if (b != null) {
          _keep(part[k], b);
          unawaited(_store(part[k], b));
        }
        done(part[k], b);
      }
    }
  }

  Future<(int, Uint8List)> _send(String path, Uint8List body) async {
    Future<(int, Uint8List)> go(String t) => post(
      Uri.parse('${baseUrl()}$path'),
      {'authorization': 'Bearer $t', 'content-type': 'application/octet-stream'},
      body,
    );
    final t = token();
    if (t == null) return (401, Uint8List(0));
    final r = await go(t);
    if (r.$1 != 401) return r;
    final fresh = await freshToken();
    return fresh == null ? r : go(fresh);
  }

  Future<void> _store(PhotoRef r, Uint8List b) async {
    try {
      await (await _file(r))?.writeAsBytes(b);
    } catch (_) {
      // a full phone: shown from memory only
    }
  }

  /// null = stored, else the error code ('offline', 'refused', 'bad_photo'...).
  Future<String?> upload(String uploadId, PreparedPhoto p) async {
    final body = Uint8List(4 + p.full.length + p.thumb.length);
    ByteData.sublistView(body).setUint32(0, p.full.length);
    body
      ..setAll(4, p.full)
      ..setAll(4 + p.full.length, p.thumb);
    try {
      final (code, answer) = await _send('/v1/page/$uploadId', body);
      if (code == 200) return null;
      final j = jsonDecode(utf8.decode(answer));
      return j is Map && j['error'] is String ? j['error'] as String : 'failed';
    } on FormatException {
      return 'failed';
    } catch (_) {
      return 'offline';
    }
  }

  /// Asks the server to check the photos of a note or a desk now. No answer is
  /// needed: the database knows the result, and without this call the server
  /// does it by itself a little later.
  Future<void> check(String itemId) async {
    try {
      await _send('/v1/check/$itemId', Uint8List(0));
    } catch (_) {
      // offline: it stays «en vérification»
    }
  }

  /// A deleted note leaves this phone too.
  Future<void> forget(String id) async {
    _memory.removeWhere((r, _) => r.id == id);
    await _clean((f) => f.uri.pathSegments.last.contains(id));
  }

  /// Oldest files first until the cache is small enough. Called at app start.
  Future<void> trim() async {
    try {
      final d = await cacheDir();
      if (d == null) return;
      final files = [
        await for (final e in d.list()) if (e is File) (e, await e.stat()),
      ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var total = files.fold(0, (s, f) => s + f.$2.size);
      for (final f in files) {
        if (total <= maxCacheBytes) return;
        total -= f.$2.size;
        await f.$1.delete();
      }
    } catch (_) {}
  }

  Future<void> _clean(bool Function(File) test) async {
    try {
      final d = await cacheDir();
      if (d == null) return;
      await for (final e in d.list()) {
        if (e is File && test(e)) await e.delete();
      }
    } catch (_) {}
  }
}

/// app_config.media_url can move the Worker; default = our own domain
/// (*.workers.dev is often blocked in Algeria), then workers.dev.
final mediaUrlProvider = Provider<String>((ref) {
  final v = ref.watch(catalogValueProvider.select((c) => c?.config['media_url']));
  return v is String && v.startsWith('https://') ? v : 'https://photos.kampus-link.com';
});

final mediaPostProvider = Provider<MediaPost>((_) => _defaultPost);

/// One cache folder per account (a private note never shows to the next
/// student of the same phone). Other accounts' folders are removed.
final mediaCacheDirProvider = Provider<Future<Directory?> Function()>((ref) {
  final uid = ref.watch(authControllerProvider.select((a) => a.userId));
  Future<Directory?>? dir;
  Future<Directory?> open() async {
    if (kIsWeb || uid == null) return null;
    final root = Directory('${(await getTemporaryDirectory()).path}/social');
    final mine = Directory('${root.path}/${sha256.convert(utf8.encode(uid)).toString().substring(0, 16)}');
    await mine.create(recursive: true);
    await for (final e in root.list()) {
      if (e is Directory && e.path.replaceAll(r'\', '/') != mine.path.replaceAll(r'\', '/')) {
        await e.delete(recursive: true);
      }
    }
    return mine;
  }

  return () => dir ??= open();
});

final mediaClientProvider = Provider<MediaClient>((ref) {
  final c = MediaClient(
    baseUrl: () => ref.read(mediaUrlProvider),
    token: () => ref.read(authRepositoryProvider).session?.accessToken,
    freshToken: () => ref.read(authRepositoryProvider).freshAccessToken(),
    post: ref.watch(mediaPostProvider),
    cacheDir: ref.watch(mediaCacheDirProvider),
  );
  unawaited(c.trim());
  return c;
});

final photoProvider = FutureProvider.autoDispose.family<Uint8List?, PhotoRef>(
  (ref, r) => ref.watch(mediaClientProvider).load(r),
);

/// A note or desk that waits for its photo check: ask the server to do it now
/// (about a second), then ask [fn] again for the result. No connection or no
/// result = still «pending», never published unchecked.
Future<SocialAnswer> checkedNow(Ref ref, String itemId, SocialAnswer a, String fn, Map<String, dynamic> params) async {
  if (a.check != 'pending') return a;
  final rpc = ref.read(socialRpcProvider);
  await ref.read(mediaClientProvider).check(itemId);
  final now = await socialCall(rpc, fn, params);
  return now.ok ? now : a;
}
