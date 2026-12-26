/// Lesson clips (+22): silent 10-20 s micro-clips shown inside a lesson.
///
/// They are NEVER inside the lesson files (builds up to 21 show a "needs a
/// newer app" card for a block type they do not know): a separate file on
/// the CDN says which clip goes after which lesson block. Everything here is
/// pure and forgiving: a missing or strange entry = no clip, never an error.
library;

import 'dart:convert';

/// Read only by builds that know clips, and only while `lesson_clips` is on.
const clipPlacementsPath = 'lesson-clips/placements.json';

/// Bigger than this is not a micro-clip: never downloaded.
const maxClipBytes = 8 * 1024 * 1024;
const maxPosterBytes = 1024 * 1024;

/// The same rule as the table lesson_clip_totals (SQL 221), which silently
/// drops the counts of any other name.
final _id = RegExp(r'^[A-Z0-9]{2,8}-[A-Z0-9]{1,8}$');
final _hash = RegExp(r'^[0-9a-fA-F]{4,64}$');
final _media = RegExp(r'^lesson-clips/[A-Za-z0-9_][A-Za-z0-9_./-]*\.(mp4|jpg|jpeg|webp|png)$');

bool _path(Object? v) => v is String && v.length < 200 && !v.contains('..') && _media.hasMatch(v);

class LessonClip {
  const LessonClip({
    required this.id,
    required this.video,
    required this.poster,
    required this.hash,
    this.bytes = 0,
    this.seconds = 0,
    this.labelsAr = const [],
  });

  final String id, video, poster, hash;
  final int bytes;
  final int seconds;

  /// What the clip shows (Arabic words of the picture), for screen readers.
  final List<String> labelsAr;

  /// Changes with the content: a new version of a clip is a new address.
  String get videoUrl => '$video?v=$hash';
  String get posterUrl => '$poster?v=$hash';

  /// Names on the phone; an old hash is an old file (cleaned up).
  String get videoFile => '${id}_$hash.mp4';
  String get posterFile => '${id}_$hash.${poster.split('.').last}';

  static LessonClip? parse(String id, Object? v) {
    if (v is! Map || !_id.hasMatch(id)) return null;
    final video = v['video'], poster = v['poster'], hash = v['hash'];
    if (!_path(video) || !'$video'.endsWith('.mp4') || !_path(poster) || '$poster'.endsWith('.mp4')) return null;
    if (hash is! String || !_hash.hasMatch(hash)) return null;
    final bytes = v['bytes'], seconds = v['duration_s'], labels = v['labels_ar'];
    if (bytes is num && bytes > maxClipBytes) return null;
    return LessonClip(
      id: id,
      video: video as String,
      poster: poster as String,
      hash: hash.toLowerCase(),
      bytes: bytes is num && bytes > 0 ? bytes.toInt() : 0,
      seconds: seconds is num && seconds > 0 ? seconds.round() : 0,
      labelsAr: [
        if (labels is List)
          for (final l in labels)
            if (l is String && l.trim().isNotEmpty) l.trim(),
      ],
    );
  }
}

class ClipPlace {
  const ClipPlace({
    required this.clip,
    required this.module,
    required this.chapter,
    required this.after,
    this.v1 = true,
    this.v2 = true,
    this.qRefs = const {},
  });

  final LessonClip clip;
  final int module;

  /// "chapter_01": block ids repeat from chapter to chapter.
  final String chapter;

  /// The clip comes right after the block with this id.
  final String after;
  final bool v1, v2;

  /// The questions of that section ("q_001").
  final Set<String> qRefs;

  static ClipPlace? parse(Object? v, Map<String, LessonClip> clips) {
    if (v is! Map) return null;
    final clip = clips[v['clip']];
    final module = v['module'], chapter = v['chapter'], after = v['after'];
    if (clip == null || module is! num || chapter is! String || after is! String || after.isEmpty) return null;
    final where = v['in'], refs = v['q_refs'];
    return ClipPlace(
      clip: clip,
      module: module.toInt(),
      chapter: chapter,
      after: after,
      v1: where is! List || where.contains('v1'),
      v2: where is! List || where.contains('v2'),
      qRefs: {
        if (refs is List)
          for (final r in refs)
            if (r is String && r.isNotEmpty) r,
      },
    );
  }
}

/// The whole placement file.
class ClipPlacements {
  const ClipPlacements({this.minBuild = 0, this.places = const []});

  static const none = ClipPlacements();

  final int minBuild;
  final List<ClipPlace> places;

  /// [build] older than the file's min_build (or a file version this app
  /// does not know) = nothing. Never throws.
  static ClipPlacements parse(String? body, {int? build}) {
    if (body == null || body.isEmpty) return none;
    try {
      final j = jsonDecode(body);
      if (j is! Map || j['v'] != 1) return none;
      final min = j['min_build'];
      final minBuild = min is num ? min.toInt() : 0;
      if (build != null && build < minBuild) return none;
      final rawClips = j['clips'], rawPlaces = j['places'];
      if (rawClips is! Map || rawPlaces is! List) return none;
      final clips = <String, LessonClip>{
        for (final e in rawClips.entries)
          if (LessonClip.parse('${e.key}', e.value) case final c?) c.id: c,
      };
      return ClipPlacements(
        minBuild: minBuild,
        places: [for (final p in rawPlaces) ?ClipPlace.parse(p, clips)],
      );
    } catch (_) {
      return none;
    }
  }

  /// Every clip that has a place, once.
  Iterable<LessonClip> get clips => {for (final p in places) p.clip.id: p.clip}.values;

  /// The clips of one stored lesson: block id -> its clips, in file order.
  /// [storedModule] is negative for a Content V2 lesson. [chapterRef] /
  /// [chapterNumber] come from the lesson's unit; without them the block id
  /// alone could be another chapter's, so no clip.
  Map<String, List<ClipPlace>> forLesson({
    required int storedModule,
    required String? chapterRef,
    required int? chapterNumber,
    required Iterable<String> blockIds,
  }) {
    final v2 = storedModule < 0;
    final chapter = chapterRef != null && chapterRef.isNotEmpty
        ? chapterRef
        : chapterNumber == null
        ? null
        : 'chapter_${'$chapterNumber'.padLeft(2, '0')}';
    if (chapter == null) return const {};
    final out = <String, List<ClipPlace>>{};
    Set<String>? ids;
    for (final p in places) {
      if (p.module != storedModule.abs() || p.chapter != chapter || !(v2 ? p.v2 : p.v1)) continue;
      if (!(ids ??= blockIds.toSet()).contains(p.after)) continue;
      final here = out.putIfAbsent(p.after, () => []);
      if (here.every((x) => x.clip.id != p.clip.id)) here.add(p);
    }
    return out;
  }
}
