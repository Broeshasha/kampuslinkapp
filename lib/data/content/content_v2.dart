import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/supabase_bootstrap.dart' show supabaseClientProvider;
import '../../ui/fhemt/models.dart' show asMap;
import '../../core/connectivity/net_health.dart';

/// CONTENT V2 preview (docs/claude/CONTENT_V2_BUILD.md): the new lessons
/// (SQL 141 get_my_content_v2) and the new WebP chapter pictures
/// (v2/art/manifest.json). Debug builds, and the founder's TEST build
/// (release + --dart-define=FHEMT_CONTENT_V2_RELEASE=true). A normal release
/// build never reads V2 (const false, tree-shaken). The server returns V2 rows
/// to testers only (percent 0), so other accounts in the test build see V1.
/// Turn it off in a debug build: --dart-define=FHEMT_CONTENT_V2=false.
const contentV2Define =
    bool.fromEnvironment('FHEMT_CONTENT_V2', defaultValue: true);
const contentV2ReleaseDefine =
    bool.fromEnvironment('FHEMT_CONTENT_V2_RELEASE', defaultValue: false);

bool contentV2Enabled({
  bool release = kReleaseMode,
  bool define = contentV2Define,
  bool releaseDefine = contentV2ReleaseDefine,
}) => define && (!release || releaseDefine);

final contentV2EnabledProvider = Provider<bool>((ref) => contentV2Enabled());

/// One call of get_my_content_v2 (module null = the list of modules).
typedef ContentV2Call = Future<Object?> Function(int? module, String? chapter);

final contentV2CallProvider = Provider<ContentV2Call?>((ref) {
  if (!ref.watch(contentV2EnabledProvider)) return null;
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  // no data: fail at once (the stored chapter, else V1, shows)
  return (module, chapter) => NetHealth.instance.guard(() {
        NetHealth.instance.skipIfNoData();
        return client
            .rpc('get_my_content_v2', params: {
              'p_module': module,
              'p_chapter': chapter,
            })
            .timeout(const Duration(seconds: 30));
      });
});

class V2Chapter {
  const V2Chapter(this.ref, this.number, this.lessons, {this.title});
  final String ref;
  final int number;
  final int lessons;

  /// The chapter title as the server sends it ({ar, fr, en} or a string).
  final Object? title;
}

class V2Module {
  const V2Module(this.id, this.chapters, this.hasExams, this.rev);
  final int id;
  final List<V2Chapter> chapters;
  final bool hasExams;
  final int rev;
}

/// The modules this account may read in V2 ({enabled:false} = none).
List<V2Module> parseV2Modules(Object? v) {
  final m = asMap(v);
  if (m['enabled'] != true) return const [];
  final out = <V2Module>[];
  for (final e in asMap(m['modules']).entries) {
    final id = int.tryParse(e.key);
    final x = asMap(e.value);
    if (id == null) continue;
    final ch = x['chapters'];
    final chapters = <V2Chapter>[];
    if (ch is List) {
      for (final c in ch) {
        final cm = asMap(c);
        final ref = cm['ref'];
        if (ref is! String) continue;
        chapters.add(V2Chapter(
          ref,
          cm['number'] is int ? cm['number'] as int : 0,
          cm['lessons'] is int ? cm['lessons'] as int : 0,
          title: cm['title'],
        ));
      }
    }
    out.add(V2Module(
      id,
      chapters,
      x['exams'] == true,
      x['rev'] is int ? x['rev'] as int : 0,
    ));
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

final contentV2ModulesProvider = FutureProvider<List<V2Module>>((ref) async {
  final call = ref.watch(contentV2CallProvider);
  if (call == null) return const [];
  return parseV2Modules(await call(null, null));
});

/// One chapter's payload, as the server sends it (lessons with cards and
/// questions, items, skills); shown raw-ish by the debug preview page.
final contentV2ChapterProvider =
    FutureProvider.family<Map<String, dynamic>, (int, String)>((ref, key) async {
  final call = ref.watch(contentV2CallProvider);
  if (call == null) return const {};
  final r = await call(key.$1, key.$2);
  return r is Map ? Map<String, dynamic>.from(r) : const {};
});
