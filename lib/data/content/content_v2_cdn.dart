import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json/json_isolate.dart';
import 'content_providers.dart' show cdnBigBytesProvider, cdnBytesProvider;
import 'content_source.dart';

final _manifest = RegExp(r'^v2/m/([0-9]+)/([0-9]+)-[0-9a-f]{16}/manifest\.json$');
final _blob = RegExp(r'^v2/b/([0-9a-f]{64})\.json$');

/// The chapter that holds the exam papers.
const v2ExamsChapter = 'exams';

/// [path] when it is a manifest of [moduleId], else null.
String? v2CdnPath(Object? path, int moduleId) =>
    path is String && _manifest.firstMatch(path)?.group(1) == '$moduleId' ? path : null;

/// Content V2 chapters from Cloudflare (+22): the module's manifest, then
/// one file per chapter, named by its sha256 (checked). Every file has
/// exactly the JSON of get_my_content_v2(module, chapter). Any problem
/// throws [CdnError]; the caller decides what to show instead.
class ContentV2Cdn {
  ContentV2Cdn(this._get, {CdnGet? big}) : _big = big ?? _get;

  final CdnGet _get;

  /// For the exams file (up to 12 MB of drawings).
  final CdnGet _big;
  final _manifests = <String, Future<Map<String, String>>>{};

  Uri _url(String path) => Uri.parse('$cdnBaseUrl$path');

  /// chapter -> file path.
  Future<Map<String, String>> _chapters(int module, int rev, String path) {
    final hit = _manifests[path];
    if (hit != null) return hit;
    final f = _manifests[path] = () async {
      final m = await decodeJsonBytes(await _get(_url(path)));
      if (m is! Map || m['schema'] != 1 || m['module_id'] != module || m['rev'] != rev) {
        throw CdnError('v2 manifest of module $module');
      }
      final chapters = m['chapters'];
      return {
        if (chapters is Map)
          for (final e in chapters.entries)
            if (e.value case {'path': final String p} when _blob.hasMatch(p)) '${e.key}': p,
      };
    }();
    // a failed read is asked again next time
    f.then<void>(
      (_) {},
      onError: (Object _) {
        _manifests.remove(path);
      },
    ).ignore();
    return f;
  }

  /// The file name (its sha256) of one chapter: the same name in a new
  /// revision = the same content.
  Future<String?> fileOf(int module, int rev, String manifestPath, String chapter) async {
    if (v2CdnPath(manifestPath, module) == null) throw CdnError('v2 path $manifestPath');
    return (await _chapters(module, rev, manifestPath))[chapter];
  }

  Future<Map<String, dynamic>> chapter(int module, int rev, String manifestPath, String chapter) async {
    if (v2CdnPath(manifestPath, module) == null) throw CdnError('v2 path $manifestPath');
    final path = (await _chapters(module, rev, manifestPath))[chapter];
    if (path == null) throw CdnError('v2 $module/$chapter is not in the manifest');
    final Object? v;
    try {
      v = await decodeJsonBytes(await (chapter == v2ExamsChapter ? _big : _get)(_url(path)), sha: _blob.firstMatch(path)!.group(1));
    } on JsonHashMismatch {
      throw CdnError('hash mismatch $path');
    }
    if (v is! Map || v['module_id'] != module || v['chapter'] != chapter) {
      throw CdnError('v2 file of another chapter ($module/$chapter)');
    }
    return v.cast<String, dynamic>();
  }
}

final contentV2CdnProvider = Provider<ContentV2Cdn>((ref) => ContentV2Cdn(
  ref.watch(cdnBytesProvider),
  big: ref.watch(cdnBigBytesProvider),
));
