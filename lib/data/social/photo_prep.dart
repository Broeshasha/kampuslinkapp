import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:nsfw_detector_flutter/nsfw_detector_flutter.dart';
import 'package:path_provider/path_provider.dart';

/// What happens to EVERY photo on the phone before it can be sent:
///   1. made small (1280 px at most) and written again: no EXIF, no GPS;
///   2. a face -> refused;
///   3. a shocking picture -> refused (Android 8 and later).
/// A check that could not run is never «OK»: the photo is then private only.

const maxPhotoSide = 1280, thumbSide = 480;
const maxPhotoBytes = 690000, maxThumbBytes = 88000;

@immutable
class PreparedPhoto {
  const PreparedPhoto({required this.full, required this.thumb, required this.width, required this.height, required this.checked});
  final Uint8List full, thumb;
  final int width, height;

  /// Every check ran and said OK.
  final bool checked;
}

/// face | shocking | broken
class PhotoRefused implements Exception {
  const PhotoRefused(this.why);
  final String why;
}

/// Removes every information block of a JPEG (EXIF with the place and the
/// phone, XMP, comments) without touching the picture. null = not a JPEG.
Uint8List? stripJpeg(Uint8List b) {
  if (b.length < 100 || b[0] != 0xff || b[1] != 0xd8) return null;
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(b, 0, 2));
  var i = 2;
  while (i + 4 <= b.length) {
    if (b[i] != 0xff) return null;
    final m = b[i + 1];
    if (m == 0xff) {
      i++;
      continue;
    }
    if (m == 0xda) {
      // nothing hidden after the end of the picture either
      for (var e = b.length - 2; e > i; e--) {
        if (b[e] == 0xff && b[e + 1] == 0xd9) {
          out.add(Uint8List.sublistView(b, i, e + 2));
          return out.takeBytes();
        }
      }
      return null;
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) return null;
    final info = m == 0xfe || (m >= 0xe1 && m <= 0xef && m != 0xe2 && m != 0xee);
    if (!info) out.add(Uint8List.sublistView(b, i, i + 2 + len));
    i += 2 + len;
  }
  return null;
}

/// Width and height from the header.
(int, int)? jpegSize(Uint8List b) {
  var i = 2;
  while (i + 9 < b.length && b[i] == 0xff) {
    final m = b[i + 1];
    if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) {
      return ((b[i + 7] << 8) | b[i + 8], (b[i + 5] << 8) | b[i + 6]);
    }
    if (m == 0xda) return null;
    i += 2 + ((b[i + 2] << 8) | b[i + 3]);
  }
  return null;
}

/// The plugins, replaced in tests.
abstract class PhotoTools {
  /// JPEG, the longer side at most [side].
  Future<Uint8List?> shrink(String path, int side, int quality);

  /// How many faces.
  Future<int> faces(String path);

  /// true = shocking. Throws when it cannot say.
  Future<bool> shocking(Uint8List jpeg);

  /// Android version number (26 = Android 8); 0 = unknown.
  Future<int> sdk();
  Future<String> tempFile(Uint8List bytes);
  Future<void> remove(String path);
}

class PhotoPrep {
  PhotoPrep(this.tools);
  final PhotoTools tools;

  /// Android 7 cannot run check 3: private notes only.
  static const minSdkPublic = 26;

  Future<bool> canGoPublic() async => await tools.sdk() >= minSdkPublic;

  Future<PreparedPhoto> prepare(String path) async {
    Uint8List? full;
    for (final q in const [78, 62, 45]) {
      final raw = await tools.shrink(path, maxPhotoSide, q);
      full = raw == null ? null : stripJpeg(raw);
      if (full == null) throw const PhotoRefused('broken');
      if (full.length <= maxPhotoBytes) break;
    }
    final size = jpegSize(full!);
    if (size == null || full.length > maxPhotoBytes || size.$1 > maxPhotoSide || size.$2 > maxPhotoSide) {
      throw const PhotoRefused('broken');
    }
    // the checks look at exactly what will be sent
    final small = await tools.tempFile(full);
    var checked = true;
    Uint8List? thumb;
    try {
      try {
        if (await tools.faces(small) > 0) throw const PhotoRefused('face');
      } on PhotoRefused {
        rethrow;
      } catch (_) {
        checked = false;
      }
      if (await canGoPublic()) {
        try {
          if (await tools.shocking(full)) throw const PhotoRefused('shocking');
        } on PhotoRefused {
          rethrow;
        } catch (_) {
          checked = false;
        }
      } else {
        checked = false;
      }
      for (final q in const [60, 40]) {
        final raw = await tools.shrink(small, thumbSide, q);
        thumb = raw == null ? null : stripJpeg(raw);
        if (thumb == null) throw const PhotoRefused('broken');
        if (thumb.length <= maxThumbBytes) break;
      }
    } finally {
      await tools.remove(small);
    }
    if (thumb!.length > maxThumbBytes) throw const PhotoRefused('broken');
    return PreparedPhoto(full: full, thumb: thumb, width: size.$1, height: size.$2, checked: checked);
  }
}

class _DeviceTools implements PhotoTools {
  int _n = 0;
  int? _sdk;

  @override
  Future<Uint8List?> shrink(String path, int side, int quality) => FlutterImageCompress.compressWithFile(
    path,
    minWidth: side,
    minHeight: side,
    quality: quality,
  );

  @override
  Future<int> faces(String path) async {
    final d = FaceDetector(options: FaceDetectorOptions(minFaceSize: 0.05, performanceMode: FaceDetectorMode.accurate));
    try {
      return (await d.processImage(InputImage.fromFilePath(path)).timeout(const Duration(seconds: 15))).length;
    } finally {
      await d.close();
    }
  }

  @override
  Future<bool> shocking(Uint8List jpeg) async {
    final d = await NsfwDetector.load();
    try {
      final r = await d.detectNSFWFromBytes(jpeg);
      if (r == null) throw StateError('no answer');
      return r.isNsfw;
    } finally {
      d.close();
    }
  }

  @override
  Future<int> sdk() async {
    if (_sdk != null) return _sdk!;
    try {
      final m = await const MethodChannel('fhemt/power').invokeMapMethod<String, Object?>('status');
      return _sdk = (m?['sdk'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<String> tempFile(Uint8List bytes) async {
    final f = File('${(await getTemporaryDirectory()).path}/fhemt_photo_${_n++}.jpg');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  /// Only files of the app's own cache: never a photo of the student.
  @override
  Future<void> remove(String path) async {
    try {
      final cache = (await getTemporaryDirectory()).absolute.path;
      final f = File(path).absolute;
      if (f.path.startsWith(cache) && !f.path.contains('..') && await f.exists()) await f.delete();
    } catch (_) {}
  }
}

final photoToolsProvider = Provider<PhotoTools>((_) => _DeviceTools());
final photoPrepProvider = Provider<PhotoPrep>((ref) => PhotoPrep(ref.watch(photoToolsProvider)));

/// false = Android 7 (or unknown): private notes only.
final canPublishProvider = FutureProvider<bool>((ref) => ref.watch(photoPrepProvider).canGoPublic());
