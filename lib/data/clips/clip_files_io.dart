import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../core/connectivity/net_health.dart';
import '../../core/logging/logger.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import 'lesson_clips.dart';

typedef ClipFetch = Future<Uint8List?> Function(String url, int maxBytes);

/// Clips and posters in the app's support folder `lesson_clips/`, one file
/// per clip AND version (`SVT-C01_1a2b3c4d.mp4`). A clip is always fetched
/// whole (~0.6 MB) and played from the file: the loop costs no more data and
/// it plays offline afterwards. Least recently used clips go first when the
/// folder is over [cap].
class ClipFiles {
  ClipFiles({ClipFetch? fetch, Future<Directory> Function()? folder})
    : _fetch = fetch ?? _httpFetch,
      _folder = folder ?? _defaultFolder;

  static const capBytes = 150 * 1024 * 1024;
  static const capBytesSmall = 60 * 1024 * 1024;

  /// 60 MB on a nearly full phone (less than 1 GB free).
  static int capFor(int? freeBytes) =>
      freeBytes != null && freeBytes < 1024 * 1024 * 1024 ? capBytesSmall : capBytes;

  final ClipFetch _fetch;
  final Future<Directory> Function() _folder;
  final _running = <String, Future<File?>>{};

  static Future<Directory> _defaultFolder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/lesson_clips');

  static Future<Uint8List?> _httpFetch(String url, int maxBytes) async {
    final r = await NetHealth.instance.guard(() {
      NetHealth.instance.skipIfNoData();
      return http.get(Uri.parse('$cdnBaseUrl$url')).timeout(const Duration(seconds: 40));
    });
    return r.statusCode == 200 && r.bodyBytes.isNotEmpty && r.bodyBytes.length <= maxBytes ? r.bodyBytes : null;
  }

  Future<File> _file(String name) async => File('${(await _folder()).path}/$name');

  Future<File?> _saved(String name) async {
    try {
      final f = await _file(name);
      if (!await f.exists() || await f.length() == 0) return null;
      unawaited(f.setLastModified(DateTime.now()).then((_) {}, onError: (_) {}));
      return f;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _get(String name, String url, int max) => _running.putIfAbsent(
    name,
    () => () async {
      try {
        if (await _saved(name) case final f?) return f;
        final bytes = await _fetch(url, max);
        if (bytes == null) return null;
        final f = await _file(name);
        await f.parent.create(recursive: true);
        // never a half file under the real name
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        return await tmp.rename(f.path);
      } catch (e) {
        appLog.info('clip file $name: ${e.runtimeType}');
        return null;
      }
    }().whenComplete(() {
      _running.remove(name);
    }),
  );

  Future<String?> savedVideo(LessonClip c) async => (await _saved(c.videoFile))?.path;

  Future<Uint8List?> savedPoster(LessonClip c) async {
    try {
      return await (await _saved(c.posterFile))?.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// The clip's file, downloaded when it is not there; null = could not.
  Future<String?> video(LessonClip c) async {
    final had = await savedVideo(c);
    if (had != null) return had;
    final f = await _get(c.videoFile, c.videoUrl, maxClipBytes);
    if (f != null) unawaited(trim(keep: {c.videoFile, c.posterFile}));
    return f?.path;
  }

  Future<Uint8List?> poster(LessonClip c) async {
    try {
      return await (await _get(c.posterFile, c.posterUrl, maxPosterBytes))?.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  static const _posterGuess = 50 * 1024;
  static const _clipGuess = 700 * 1024;

  /// What saving [clips] would still download (never more than the cap).
  Future<int> missingBytes(Iterable<LessonClip> clips) async {
    var n = 0;
    for (final c in clips) {
      if (await _saved(c.videoFile) == null) n += c.bytes > 0 ? c.bytes : _clipGuess;
      if (await _saved(c.posterFile) == null) n += _posterGuess;
    }
    return n > capBytes ? capBytes : n;
  }

  /// Saves posters and clips for offline until the cap is reached (what is
  /// already there stays). false = something could not be fetched.
  Future<bool> saveAll(Iterable<LessonClip> clips, {bool Function()? stop, int? freeBytes}) async {
    final cap = capFor(freeBytes);
    var ok = true;
    var misses = 0;
    var size = await sizeBytes();
    for (final c in clips) {
      if (stop?.call() ?? false) return ok;
      if (await _saved(c.videoFile) != null && await _saved(c.posterFile) != null) continue;
      final need = c.bytes > 0 ? c.bytes : _clipGuess;
      if (size + need > cap) {
        // room is made only from clips nobody asked for this time
        await trim(max: cap - need, keep: {for (final k in clips) ...[k.videoFile, k.posterFile]});
        size = await sizeBytes();
        if (size + need > cap) return ok; // full: the rest shows online
      }
      final poster = await _get(c.posterFile, c.posterUrl, maxPosterBytes);
      final video = await _get(c.videoFile, c.videoUrl, maxClipBytes);
      size += (await poster?.length() ?? 0) + (await video?.length() ?? 0);
      if (poster == null || video == null) {
        ok = false;
        if (++misses >= 5) return false; // the line is dead: try later
      } else {
        misses = 0;
      }
    }
    return ok;
  }

  Future<List<File>> _all() async {
    final d = await _folder();
    if (!await d.exists()) return const [];
    return [
      await for (final e in d.list())
        if (e is File) e,
    ];
  }

  static String _name(File f) => f.uri.pathSegments.last;

  /// Files of an older version of a clip, or of a clip that is gone.
  Future<int> cleanOld(Iterable<LessonClip> current) async {
    final keep = {for (final c in current) ...[c.videoFile, c.posterFile]};
    var n = 0;
    try {
      for (final f in await _all()) {
        if (keep.contains(_name(f)) || _running.keys.any(_name(f).startsWith)) continue;
        try {
          await f.delete();
          n++;
        } catch (_) {}
      }
    } catch (_) {}
    return n;
  }

  /// Least recently used first, never [keep].
  Future<void> trim({int max = capBytes, Set<String> keep = const {}}) async {
    try {
      final files = [for (final f in await _all()) (f, await f.stat())];
      var total = files.fold<int>(0, (s, e) => s + e.$2.size);
      files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final (f, st) in files) {
        if (total <= max) break;
        if (keep.contains(_name(f))) continue;
        try {
          await f.delete();
          total -= st.size;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<int> sizeBytes() async {
    try {
      var n = 0;
      for (final f in await _all()) {
        n += await f.length();
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    for (final f in await _all().catchError((_) => <File>[])) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }
}

VideoPlayerController clipFileController(String path) => VideoPlayerController.file(
  File(path),
  // silent, and never stops the student's own music
  videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
);
