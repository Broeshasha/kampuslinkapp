import '../content/content_source.dart' show cdnBaseUrl;

/// Web: no disk cache, no proxy. Same API as video_cache_io.dart.
class VideoCache {
  VideoCache({required int Function() budget});

  Future<Uri> urlFor(String cdnPath) async => Uri.parse('$cdnBaseUrl$cdnPath');

  Future<void> prefetchHead(String cdnPath, int bytes) async {}

  Future<int> sizeBytes() async => 0;

  Future<void> clear() async {}

  Future<void> settle({Duration max = const Duration(seconds: 5)}) async {}

  Future<void> close() async {}
}
