import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/models.dart' show asMap;
import '../../ui/fhemt/tokens.dart' show parseHexColor;
import '../content/content_source.dart' show cdnBaseUrl;
import '../content/content_v2.dart' show contentV2EnabledProvider;

/// The 3 shapes of a chapter picture (docs/claude/ART_MANIFEST.md).
enum ArtShape {
  /// Quick picks grid, list rows: 1:1, viewBox 0 0 240 240.
  square,

  /// Today's plan hero: 16:9, viewBox 0 0 640 360.
  wide,

  /// 2-minute cards (Reels shelf): 3:4, viewBox 0 0 300 400.
  tall,
}

/// One chapter's pictures + tint.
class ArtEntry {
  const ArtEntry({this.files = const {}, this.tint});
  final Map<ArtShape, String> files;
  final Color? tint;

  String? url(ArtShape shape) {
    final p = files[shape];
    return p == null ? null : '$cdnBaseUrl$p';
  }
}

/// v1/art/manifest.json: chapter id ("3002-ch2") -> files + tint.
class ArtManifest {
  const ArtManifest(this.chapters);
  final Map<String, ArtEntry> chapters;

  static const path = 'v1/art/manifest.json';

  /// Content V2 pictures (WebP, tools/art_v2.py): debug builds only.
  static const v2Path = 'v2/art/manifest.json';
  static const empty = ArtManifest({});

  ArtEntry? operator [](String? id) => id == null ? null : chapters[id];

  /// [other]'s chapters win (V2 over V1).
  ArtManifest overlaid(ArtManifest other) =>
      other.chapters.isEmpty ? this : ArtManifest({...chapters, ...other.chapters});

  /// Tolerant: bad entries skipped; a path must stay under v1/art/ and end
  /// in .svg (never an outside address). [v2]: under v2/art/, ending in .webp.
  factory ArtManifest.fromJson(Object? v, {bool v2 = false}) {
    final out = <String, ArtEntry>{};
    for (final e in asMap(asMap(v)['chapters']).entries) {
      final m = asMap(e.value);
      final files = <ArtShape, String>{};
      for (final shape in ArtShape.values) {
        final p = m[shape.name];
        if (p is String && (v2 ? validV2ArtPath(p) : validArtPath(p))) {
          files[shape] = p;
        }
      }
      final tint = parseHexColor(m['tint'] is String ? m['tint'] as String : null);
      if (files.isNotEmpty || tint != null) {
        out[e.key] = ArtEntry(files: files, tint: tint);
      }
    }
    return ArtManifest(out);
  }
}

bool validArtPath(String p) =>
    p.startsWith('v1/art/') &&
    p.endsWith('.svg') &&
    !p.contains('..') &&
    RegExp(r'^[A-Za-z0-9/_\-.]+$').hasMatch(p);

bool validV2ArtPath(String p) =>
    p.startsWith('v2/art/') &&
    p.endsWith('.webp') &&
    !p.contains('..') &&
    RegExp(r'^[A-Za-z0-9/_\-.]+$').hasMatch(p);

/// A picture file the phone draws as a bitmap (V2), not as an SVG.
bool isBitmapArt(String? url) => url != null && url.endsWith('.webp');

const artManifestCacheKey = 'art_manifest_cache';
const artManifestV2CacheKey = 'art_manifest_v2_cache';

/// The manifest: the copy on the phone at once, then the CDN once per run.
/// No manifest yet (today: no art exists) = every tile draws its fallback.
final artManifestProvider = FutureProvider<ArtManifest>((ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  final v2 = ref.watch(contentV2EnabledProvider);
  ArtManifest parse(String? t, {bool v2 = false}) {
    if (t == null) return ArtManifest.empty;
    try {
      return ArtManifest.fromJson(jsonDecode(t), v2: v2);
    } catch (_) {
      return ArtManifest.empty;
    }
  }

  void refresh(String path, String key) {
    final saved = prefs.getString(key);
    unawaited(() async {
      try {
        final r = await http
            .get(Uri.parse('$cdnBaseUrl$path'))
            .timeout(const Duration(seconds: 15));
        if (r.statusCode == 200 && r.bodyBytes.length < 256 * 1024) {
          final text = utf8.decode(r.bodyBytes);
          jsonDecode(text); // only a good file replaces the saved one
          if (text != saved) {
            await prefs.setString(key, text);
            ref.invalidateSelf();
          }
        }
      } catch (_) {
        // offline / no manifest yet: the saved one (or none) stays
      }
    }());
  }

  refresh(ArtManifest.path, artManifestCacheKey);
  final v1 = parse(prefs.getString(artManifestCacheKey));
  if (!v2) return v1;
  // debug builds (Content V2 preview): the V2 WebP pictures over the V1 ones
  refresh(ArtManifest.v2Path, artManifestV2CacheKey);
  return v1.overlaid(parse(prefs.getString(artManifestV2CacheKey), v2: true));
});

/// Loads one picture's bytes (null = none: the fallback stays).
typedef ArtLoader = Future<Uint8List?> Function(String url);

/// Pictures kept on the phone (support folder art/), like the spotlight
/// pictures: a saved one is shown at once, refreshed after 7 days.
class ArtCache {
  static final Map<String, Future<Uint8List?>> _mem = {};

  /// A chapter SVG is at most 60 KB (ART_MANIFEST.md).
  static const maxBytes = 60 * 1024;

  static Future<Uint8List?> load(String url) =>
      _mem.putIfAbsent(url, () => _load(url));

  static String fileName(String url) =>
      (Uri.tryParse(url)?.path ?? url).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  static Future<Uint8List?> _load(String url) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/art/${fileName(url)}');
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        final age = DateTime.now().difference(await f.lastModified());
        if (age.inDays >= 7) unawaited(_fetch(url, f));
        return bytes;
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
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty || r.bodyBytes.length > maxBytes) {
        return null;
      }
      await f.parent.create(recursive: true);
      await f.writeAsBytes(r.bodyBytes, flush: true);
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}

final artLoaderProvider = Provider<ArtLoader>((ref) => ArtCache.load);
