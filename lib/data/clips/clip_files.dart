/// The clips and posters kept on the phone (clip_files_io.dart). The web has
/// no disk copy: the player streams from the CDN.
library;

export 'clip_files_stub.dart' if (dart.library.io) 'clip_files_io.dart';
