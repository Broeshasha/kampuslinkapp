import 'dart:typed_data';

import 'package:video_player/video_player.dart';

import 'lesson_clips.dart';

/// Web: nothing is kept.
class ClipFiles {
  ClipFiles({Future<Uint8List?> Function(String url, int maxBytes)? fetch, Object? folder, int? cap, Object? freeBytes});

  Future<String?> savedVideo(LessonClip c) async => null;
  Future<Uint8List?> savedPoster(LessonClip c) async => null;
  Future<String?> video(LessonClip c) async => null;
  Future<Uint8List?> poster(LessonClip c) async => null;
  Future<int> missingPosterBytes(Iterable<LessonClip> clips) async => 0;
  Future<bool> savePosters(Iterable<LessonClip> clips, {bool Function()? stop}) async => true;
  Future<int> cleanOld(Iterable<LessonClip> current) async => 0;
  Future<int> sizeBytes() async => 0;
  Future<void> clear() async {}
}

VideoPlayerController clipFileController(String path) => throw UnsupportedError('no clip files on the web');
