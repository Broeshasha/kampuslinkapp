import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/games/games_providers.dart' show lastPlayedProvider;
import '../../../../data/home/art_manifest.dart';
import '../../../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../../../data/resume/resume_store.dart' show resumeProvider;
import '../../tokens.dart' show FSubject, subjectForModule;
import 'chapter_art.dart';

/// The chapter pictures for a main tab (Home, Study, Play): the manifest
/// (V2 WebP only in debug / the founder's test build; normal release = V1,
/// no pictures yet, so every tile keeps its fallback), how to load a
/// picture, the student's module per subject and the chapter they are on.
class AppArtScope extends ConsumerWidget {
  const AppArtScope({super.key, required this.child});
  final Widget child;

  /// Pure (tested): subject -> the student's module, from their modules.
  static Map<FSubject, int> modulesOf(Iterable<int> moduleIds) {
    final out = <FSubject, int>{};
    // LP has two modules of one subject: the main one has the lower id
    for (final id in [...moduleIds]..sort()) {
      final s = subjectForModule(id);
      if (s != FSubject.general) out.putIfAbsent(s, () => id);
    }
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = ref.watch(artManifestProvider).value ?? ArtManifest.empty;
    var modules = const <FSubject, int>{};
    final current = <int, String>{};
    // what the phone already knows; any of these missing = chapter 1
    try {
      final list = ref.watch(visibleModulesProvider).value ?? const [];
      modules = modulesOf(list.map((m) => m.id));
    } catch (_) {}
    try {
      final last = ref.watch(lastPlayedProvider);
      if (last != null) current[last.moduleId] = '${last.moduleId}-${last.chapterRef}';
    } catch (_) {}
    try {
      final res = ref.watch(resumeProvider);
      if (res != null && res.moduleId > 0 && res.chapterRef != null) {
        current[res.moduleId] = '${res.moduleId}-${res.chapterRef}';
      }
    } catch (_) {}
    return ArtScope(
      manifest: manifest,
      loader: ref.watch(artLoaderProvider),
      modules: modules,
      current: current,
      child: child,
    );
  }
}
