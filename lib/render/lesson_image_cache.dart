import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Lesson pictures given as an internet link (figure asset `type: image`,
/// `url: https://...`) are kept on the phone (support folder `lesson_img/`),
/// like the chapter pictures (ArtCache): a saved one shows at once, also
/// offline, and is refreshed in the background after 7 days.
/// Before this, Image.network kept them only in memory, so after the app was
/// closed they were gone offline. Anything that fails (too big, not 200,
/// offline and never saved) falls back to the old Image.network behaviour.
class LessonImageCache {
  LessonImageCache._();

  /// A lesson photo is at most 2 MB (bigger ones are not saved).
  static const maxBytes = 2 * 1024 * 1024;
  static const refreshAfter = Duration(days: 7);

  static final Map<String, Future<Uint8List?>> _mem = {};

  /// Tests replace the folder and the download.
  static Future<Directory> Function() folder = _defaultFolder;
  static Future<http.Response> Function(Uri url) fetch = _defaultFetch;

  static Future<Directory> _defaultFolder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/lesson_img');
  static Future<http.Response> _defaultFetch(Uri url) =>
      http.get(url).timeout(const Duration(seconds: 20));

  /// Total size cap on the phone (polish 3): 50 MB, 25 MB in lite mode.
  /// Oldest first (by file date); checked at start and every 20 saves.
  static const capBytes = 50 * 1024 * 1024;
  static const capBytesLite = 25 * 1024 * 1024;
  static int cap = capBytes;
  static int _savesSinceTrim = 0;

  /// Bytes on the phone now.
  static Future<int> sizeBytes() async {
    try {
      final d = await folder();
      if (!await d.exists()) return 0;
      var n = 0;
      await for (final e in d.list()) {
        if (e is File) n += await e.length();
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// Deletes the oldest pictures until the folder is under [maxBytes].
  /// Returns how many files were deleted.
  static Future<int> trim([int? maxBytes]) async {
    final limit = maxBytes ?? cap;
    try {
      final d = await folder();
      if (!await d.exists()) return 0;
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final e in d.list()) {
        if (e is! File) continue;
        final st = await e.stat();
        files.add((e, st.size, st.modified));
        total += st.size;
      }
      if (total <= limit) return 0;
      files.sort((a, b) => a.$3.compareTo(b.$3)); // oldest first
      var deleted = 0;
      for (final f in files) {
        if (total <= limit) break;
        try {
          await f.$1.delete();
          total -= f.$2;
          deleted++;
        } catch (_) {}
      }
      return deleted;
    } catch (_) {
      return 0;
    }
  }

  /// Settings > "Clear saved pictures".
  static Future<void> clear() async {
    _mem.clear();
    try {
      final d = await folder();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  /// Forget the loads in flight (tests).
  static void clearMemory() => _mem.clear();

  /// Stable across app versions: FNV-1a of the whole link + the file's name.
  static String fileName(String url) {
    var h = 0x811c9dc5;
    for (final c in url.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    final last = (Uri.tryParse(url)?.path ?? url).split('/').last;
    final safe = last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return '${h.toRadixString(16).padLeft(8, '0')}_'
        '${safe.length > 60 ? safe.substring(safe.length - 60) : safe}';
  }

  /// The picture's bytes: the saved copy, else downloaded and saved.
  /// null = none (the caller falls back to Image.network).
  /// Only loads still running are kept in memory (no growing byte map on
  /// 2 GB phones); a finished picture is read again from the file.
  static Future<Uint8List?> load(String url) => _mem.putIfAbsent(
      url,
      // a block body: returning the removed Future would make it wait on itself
      () => _load(url).whenComplete(() {
            _mem.remove(url);
          }));

  static Future<Uint8List?> _load(String url) async {
    try {
      final f = File('${(await folder()).path}/${fileName(url)}');
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        final age = DateTime.now().difference(await f.lastModified());
        if (age >= refreshAfter) unawaited(_fetch(url, f));
        if (bytes.isNotEmpty) return bytes;
      }
      final got = await _fetch(url, f);
      if (got == null) _mem.remove(url);
      return got;
    } catch (_) {
      _mem.remove(url);
      return null;
    }
  }

  static Future<Uint8List?> _fetch(String url, File f) async {
    try {
      final r = await fetch(Uri.parse(url));
      if (r.statusCode != 200 ||
          r.bodyBytes.isEmpty ||
          r.bodyBytes.length > maxBytes) {
        return null;
      }
      await f.parent.create(recursive: true);
      await f.writeAsBytes(r.bodyBytes, flush: true);
      if (++_savesSinceTrim >= 20) {
        _savesSinceTrim = 0;
        unawaited(trim());
      }
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}

/// A lesson picture from a link that also shows offline once seen online.
class CachedLessonImage extends StatefulWidget {
  const CachedLessonImage({
    super.key,
    required this.url,
    this.height,
    this.cacheHeight,
    this.fit = BoxFit.contain,
    this.semanticLabel,
  });

  final String url;
  final double? height;
  final int? cacheHeight;
  final BoxFit fit;
  final String? semanticLabel;

  @override
  State<CachedLessonImage> createState() => _CachedLessonImageState();
}

class _CachedLessonImageState extends State<CachedLessonImage> {
  late Future<Uint8List?> _bytes = LessonImageCache.load(widget.url);

  @override
  void didUpdateWidget(CachedLessonImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _bytes = LessonImageCache.load(widget.url);
  }

  Widget _none(BuildContext context, Object error, StackTrace? stack) =>
      const SizedBox.shrink();

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return SizedBox(height: widget.height);
          }
          final bytes = snap.data;
          if (bytes != null) {
            return Image.memory(
              bytes,
              height: widget.height,
              cacheHeight: widget.cacheHeight,
              fit: widget.fit,
              semanticLabel: widget.semanticLabel,
              gaplessPlayback: true,
              errorBuilder: _none,
            );
          }
          // not saved (too big / server error / offline first time): as before
          return Image.network(
            widget.url,
            height: widget.height,
            cacheHeight: widget.cacheHeight,
            fit: widget.fit,
            semanticLabel: widget.semanticLabel,
            errorBuilder: _none,
          );
        },
      );
}
