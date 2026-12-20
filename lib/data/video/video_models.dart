import 'dart:convert';

/// Videos (phase D, founder 19 Dec). One catalog file per module on the CDN:
/// `v2/video/<module id>.json`. THE format: docs/claude/VIDEO_CATALOG_SCHEMA.md
/// (shared with the video factory). Streaming only: nothing here is a download.
///
/// {"v":1, "module":3013, "videos":[{"id":"chem-c1-redox", "kind":"chapter",
///   "chapter":1, "skill":"chem.c1.s2", "mc":null, "style":"board",
///   "title":{"ar":"…","fr":"…","en":"…"}, "dur":42, "bac":0.8,
///   "hd":"v2/video/f/chem-c1-redox/720.mp4", "sd":"v2/video/f/chem-c1-redox/480.mp4",
///   "poster":"v2/video/f/chem-c1-redox/poster.webp",
///   "cc":{"ar":"v2/video/f/chem-c1-redox/ar.vtt","fr":"…"}}]}
enum VideoKind {
  /// The chapter's video (top of the chapter in Study).
  chapter,

  /// One skill (Reels).
  skill,

  /// "Watch why (30s)": one misconception, after a wrong answer.
  mistake;

  static VideoKind? byName(Object? v) {
    for (final k in values) {
      if (k.name == v) return k;
    }
    return null;
  }
}

class VideoItem {
  const VideoItem({
    required this.id,
    required this.moduleId,
    required this.kind,
    required this.hd,
    this.sd,
    this.chapter,
    this.skill,
    this.misconception,
    this.style = '',
    this.title = const {},
    this.durationS = 0,
    this.bac = 0,
    this.poster,
    this.captions = const {},
  });

  final String id;
  final int moduleId;
  final VideoKind kind;

  /// CDN paths (relative to the CDN base), 720p and the lite 480p.
  final String hd;
  final String? sd;
  final int? chapter;
  final String? skill;
  final String? misconception;

  /// board | animation | experiment | talk … (Reels rotate styles).
  final String style;
  final Map<String, String> title;
  final int durationS;

  /// Bac frequency 0..1 (how often this appears in the bac).
  final double bac;
  final String? poster;

  /// lang -> WebVTT path.
  final Map<String, String> captions;

  String titleIn(String lang) =>
      title[lang] ?? title['ar'] ?? title['fr'] ?? (title.isEmpty ? '' : title.values.first);

  /// The path to stream ([lite] = 480p when there is one).
  String path({required bool lite}) => lite && sd != null ? sd! : hd;

  /// Captions: Arabic only (advisor 20 Dec), whatever the app language.
  String? captionPath(String lang) => captions['ar'];

  static VideoItem? fromJson(Object? v, int moduleId) {
    if (v is! Map) return null;
    final id = v['id'];
    final kind = VideoKind.byName(v['kind']);
    final hd = v['hd'];
    if (id is! String || !_idOk.hasMatch(id) || kind == null || hd is! String || !_safePath(hd)) {
      return null;
    }
    // QA: a row marked for review is never shown (no qa = test set, shown)
    final qa = v['qa'];
    if (qa is Map && qa['status'] != null && qa['status'] != 'pass') return null;
    final sd = v['sd'] is String && _safePath(v['sd'] as String) ? v['sd'] as String : null;
    final poster = v['poster'] is String && _safePath(v['poster'] as String) ? v['poster'] as String : null;
    final skill = _str(v['skill']) ?? _str(v['key']); // "key" = the factory's name
    final ids = v['misconception_ids'];
    final mc = _str(v['mc']) ?? (ids is List && ids.isNotEmpty ? _str(ids.first) : null);
    if (kind == VideoKind.mistake && mc == null) return null;
    final ch = v['chapter'];
    return VideoItem(
      id: id,
      moduleId: moduleId,
      kind: kind,
      hd: hd,
      sd: sd,
      chapter: ch is num ? ch.toInt() : null,
      skill: skill,
      misconception: mc,
      style: v['style'] is String ? v['style'] as String : '',
      title: _strings(v['title']),
      durationS: v['dur'] is num ? (v['dur'] as num).toInt() : 0,
      bac: v['bac'] is num ? (v['bac'] as num).toDouble().clamp(0.0, 1.0) : 0,
      poster: poster,
      captions: {
        for (final e in _strings(v['cc']).entries)
          if (_safePath(e.value)) e.key: e.value,
      },
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'hd': hd,
    'sd': ?sd,
    'chapter': ?chapter,
    'skill': ?skill,
    'mc': ?misconception,
    'style': style,
    'title': title,
    'dur': durationS,
    'bac': bac,
    'poster': ?poster,
    'cc': captions,
  };
}

final _idOk = RegExp(r'^[A-Za-z0-9_-]{1,48}$');

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

Map<String, String> _strings(Object? v) => v is Map
    ? {
        for (final e in v.entries)
          if (e.value is String && (e.value as String).isNotEmpty) '${e.key}': e.value as String,
      }
    : const {};

/// Only our own CDN paths (no host, no "..", no query).
bool _safePath(String p) =>
    p.isNotEmpty &&
    p.length < 300 &&
    !p.contains('..') &&
    !p.contains('://') &&
    !p.startsWith('/') &&
    RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(p);

/// One module's catalog. A missing or unreadable file = no videos.
class VideoCatalog {
  const VideoCatalog(this.moduleId, this.videos);

  final int moduleId;
  final List<VideoItem> videos;

  static VideoCatalog parse(int moduleId, String body) {
    try {
      final j = jsonDecode(body);
      if (j is! Map || j['videos'] is! List) return VideoCatalog(moduleId, const []);
      final seen = <String>{};
      return VideoCatalog(moduleId, [
        for (final v in j['videos'] as List)
          if (VideoItem.fromJson(v, moduleId) case final VideoItem item when seen.add(item.id)) item,
      ]);
    } on FormatException {
      return VideoCatalog(moduleId, const []);
    }
  }
}

/// All the student's catalogs together.
class VideoLibrary {
  const VideoLibrary(this.byModule);
  static const empty = VideoLibrary({});

  final Map<int, List<VideoItem>> byModule;

  bool get isEmpty => byModule.values.every((l) => l.isEmpty);

  Iterable<VideoItem> get all => byModule.values.expand((l) => l);

  VideoItem? byId(String id) {
    for (final v in all) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// The chapter video of [chapter] in [moduleId] (first one), or null.
  VideoItem? chapterVideo(int moduleId, int chapter) {
    for (final v in byModule[moduleId] ?? const <VideoItem>[]) {
      if (v.kind == VideoKind.chapter && v.chapter == chapter) return v;
    }
    return null;
  }

  /// The mistake video for misconception [mc] (any module of the student).
  VideoItem? mistakeVideo(String mc, {int? moduleId}) {
    final pool = moduleId == null ? all : (byModule[moduleId] ?? const <VideoItem>[]);
    for (final v in pool) {
      if (v.kind == VideoKind.mistake && v.misconception == mc) return v;
    }
    return null;
  }
}
