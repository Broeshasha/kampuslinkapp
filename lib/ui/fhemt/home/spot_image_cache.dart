import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Spotlight pictures kept on the phone (founder: "cached offline"). One
/// file per picture in the app's support folder (not the gallery). A saved
/// picture is shown at once and refreshed in the background once a day.
/// Any failure -> null (the slide draws its colour + icon instead).
class SpotImageCache {
  static final Map<String, Future<Uint8List?>> _mem = {};

  /// Max size of one picture (they are ~40 KB).
  static const maxBytes = 400 * 1024;

  static Future<Uint8List?> load(String url) =>
      _mem.putIfAbsent(url, () => _load(url));

  static String fileName(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    return path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }

  static Future<Uint8List?> _load(String url) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/spot_img/${fileName(url)}');
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        final age = DateTime.now().difference(await f.lastModified());
        if (age.inHours >= 24) unawaited(_fetch(url, f));
        return bytes;
      }
      final got = await _fetch(url, f);
      if (got == null) _mem.remove(url); // try again next time
      return got;
    } catch (_) {
      _mem.remove(url);
      return null;
    }
  }

  static Future<Uint8List?> _fetch(String url, File f) async {
    try {
      // a slow download only keeps the drawn art a bit longer; a stuck
      // one is dropped (tried again on the next start)
      final r = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 25));
      if (r.statusCode != 200 ||
          r.bodyBytes.isEmpty ||
          r.bodyBytes.length > maxBytes) {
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
