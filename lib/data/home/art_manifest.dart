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
import '../../core/connectivity/net_health.dart';
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;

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
  const ArtEntry({this.files = const {}, this.lite = const {}, this.tint});
  final Map<ArtShape, String> files;

  /// Smaller copies (V2 `square_lite` ...: half size) for small tiles.
  final Map<ArtShape, String> lite;
  final Color? tint;

  /// [small]: the lite copy when the manifest has one (else the full one).
  String? url(ArtShape shape, {bool small = false}) {
    final p = (small ? lite[shape] : null) ?? files[shape];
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

  ArtEntry? operator [](String? id) =>
      id == null ? null : chapters[id] ?? chapters[shortKey(id)];

  /// "3003-chapter_02" -> "3003-ch2" (the V2 manifest has both spellings;
  /// the short one is the one we list). Other ids unchanged.
  static String shortKey(String id) {
    final m = RegExp(r'^(\d+)-(?:ch|chapter_)0*(\d+)$').firstMatch(id);
    return m == null ? id : '${m[1]}-ch${m[2]}';
  }

  /// The module of a chapter id ("3003-ch2" -> 3003), null if none.
  static int? moduleOf(String? id) =>
      id == null ? null : int.tryParse(RegExp(r'^(\d+)-').firstMatch(id)?[1] ?? '');

  /// A module's chapters that have a picture, in order: ch1, ch2, ...
  /// Only the short "-chN" keys (no duplicates).
  List<String> chaptersOf(int moduleId) {
    final re = RegExp('^$moduleId-ch(\\d+)\$');
    final found = <(int, String)>[];
    for (final e in chapters.entries) {
      final m = re.firstMatch(e.key);
      if (m != null && e.value.files.isNotEmpty) found.add((int.parse(m[1]!), e.key));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  /// The pictures to show for a module, starting at [start] (the chapter
  /// the student is on, when known; else chapter 1).
  List<String> rotationFor(int moduleId, {String? start}) {
    final all = chaptersOf(moduleId);
    final s = start == null ? null : shortKey(start);
    final i = s == null ? -1 : all.indexOf(s);
    if (i > 0) return [...all.sublist(i), ...all.sublist(0, i)];
    if (i < 0 && start != null && this[start]?.files.isNotEmpty == true) {
      return [start, ...all];
    }
    return all;
  }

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
      final lite = <ArtShape, String>{};
      bool ok(Object? p) =>
          p is String && (v2 ? validV2ArtPath(p) : validArtPath(p));
      for (final shape in ArtShape.values) {
        final p = m[shape.name];
        if (ok(p)) files[shape] = p as String;
        final l = m['${shape.name}_lite'];
        if (ok(l)) lite[shape] = l as String;
      }
      final tint = parseHexColor(m['tint'] is String ? m['tint'] as String : null);
      if (files.isNotEmpty || tint != null) {
        out[e.key] = ArtEntry(files: files, lite: lite, tint: tint);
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

/// The art list is asked at most this often (polish 9).
const artListFresh = Duration(minutes: 10);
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
    // offline / no data: the saved list stays, nothing is asked
    if (NetHealth.instance.isNoData || !ref.read(isOnlineProvider)) return;
    // polish 9: asked less than 10 minutes ago (also after our own
    // invalidateSelf below): the saved list
    final at = DateTime.tryParse(prefs.getString('$key:at') ?? '');
    if (saved != null && at != null && DateTime.now().difference(at).abs() < artListFresh) return;
    unawaited(() async {
      try {
        final r = await NetHealth.instance.guard(() => http
            .get(Uri.parse('$cdnBaseUrl$path'))
            .timeout(const Duration(seconds: 15)));
        if (r.statusCode == 200 && r.bodyBytes.length < 256 * 1024) {
          final text = utf8.decode(r.bodyBytes);
          jsonDecode(text); // only a good file replaces the saved one
          await prefs.setString('$key:at', DateTime.now().toIso8601String());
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
