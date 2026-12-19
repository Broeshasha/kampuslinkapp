/// The video disk cache (phase D). On Android / iOS / desktop a tiny local
/// proxy (127.0.0.1 only) streams byte ranges from the CDN and keeps what was
/// played in an LRU folder (video_cache_io.dart). On the web there is no disk
/// cache: the player streams straight from the CDN.
library;

export 'video_cache_stub.dart' if (dart.library.io) 'video_cache_io.dart';
