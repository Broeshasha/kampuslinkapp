import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';

/// JSON bigger than this is decoded on a background isolate, so a weak
/// phone keeps drawing frames (a 150 KB lesson takes ~50-150 ms to decode
/// on a 2 GB phone; on the UI thread that is dropped frames, and many in
/// a row during a download can freeze the app). Smaller JSON stays here:
/// starting an isolate costs more than decoding it.
const isolateJsonMinBytes = 50 * 1024;

/// Test hook: counts decodes sent to an isolate.
@visibleForTesting
int debugIsolateDecodes = 0;

/// [text] decoded; on a background isolate when it is big.
Future<Object?> decodeJsonText(String text) async {
  if (text.length < isolateJsonMinBytes) return jsonDecode(text);
  debugIsolateDecodes++;
  return compute(_decodeText, text, debugLabel: 'json');
}

Object? _decodeText(String text) => jsonDecode(text);

class JsonHashMismatch implements Exception {
  const JsonHashMismatch();
  @override
  String toString() => 'JsonHashMismatch';
}

/// UTF-8 [bytes] decoded (and their sha256 checked against [sha] when
/// given) - both on a background isolate when the file is big. Throws
/// [JsonHashMismatch] / FormatException like the inline code did.
Future<Object?> decodeJsonBytes(Uint8List bytes, {String? sha}) async {
  if (bytes.length < isolateJsonMinBytes) return _decodeBytes((bytes, sha));
  debugIsolateDecodes++;
  return compute(_decodeBytes, (bytes, sha), debugLabel: 'json');
}

Object? _decodeBytes((Uint8List, String?) job) {
  final (bytes, sha) = job;
  if (sha != null && sha256.convert(bytes).toString() != sha) {
    throw const JsonHashMismatch();
  }
  return jsonDecode(utf8.decode(bytes));
}
