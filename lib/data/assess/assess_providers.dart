import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/phase2_flags.dart';
import '../content/content_v2.dart' show V2Module;
import '../content/content_v2_study.dart';
import '../providers.dart';
import '../sync/sync_controller.dart';
import 'assess_models.dart';
import 'assess_store.dart';
import 'v2_assess.dart';

final assessStoreProvider = Provider<AssessStore>(
  (ref) => AssessStore(
    ref.watch(appDatabaseProvider),
    ref.watch(outboxRepositoryProvider),
  ),
);

/// Reloaded after every successful sync (new downloads).
void _afterSync(Ref ref) =>
    ref.watch(syncControllerProvider.select((s) => s.lastSyncedAt));

final v2AssessStoreProvider = Provider<V2AssessStore>(
  (ref) => V2AssessStore(ref.watch(appDatabaseProvider)),
);

/// The module when its practice comes from Content V2 (the V2-only
/// subjects, once their chapters are on the phone); else null.
final _v2ModuleProvider = FutureProvider.family<V2Module?, int>((
  ref,
  moduleId,
) async {
  if (!usesV2Assess(moduleId)) return null;
  if (!ref.watch(phase2FlagsProvider.select((f) => f.v2Practice))) return null;
  if (ref.watch(contentV2StudyProvider) == null) return null;
  return (await ref.watch(contentV2StudyModuleProvider(moduleId).future))
      ?.module;
});

/// One row per chapter with practice. No `count` = the chapter was stored
/// by an older app version, its practice comes when it is opened.
final practiceIndexProvider =
    FutureProvider.family<List<Map<String, dynamic>>, int>((
      ref,
      moduleId,
    ) async {
      _afterSync(ref);
      final v1 = await ref.watch(assessStoreProvider).practiceIndex(moduleId);
      if (v1.isNotEmpty || !usesV2Assess(moduleId)) return v1;
      final m = await ref.watch(_v2ModuleProvider(moduleId).future);
      final study = ref.watch(contentV2StudyProvider);
      if (m == null || study == null) return const [];
      final out = <Map<String, dynamic>>[];
      for (final c in m.chapters) {
        final n = await study.assess.practiceCount(m.id, c.ref);
        if (n == 0) continue;
        out.add({'chapter_ref': c.ref, 'unit_number': c.number, 'count': ?n});
      }
      return out;
    });

/// The papers of a module, for the list of papers. A V2-only subject
/// downloads its exams file here (several MB): watch it only on that page,
/// and [examEntryProvider] everywhere else.
final examIndexProvider =
    FutureProvider.family<List<Map<String, dynamic>>, int>((
      ref,
      moduleId,
    ) async {
      _afterSync(ref);
      final v1 = await ref.watch(assessStoreProvider).examIndex(moduleId);
      if (v1.isNotEmpty || !usesV2Assess(moduleId)) return v1;
      final m = await ref.watch(_v2ModuleProvider(moduleId).future);
      final study = ref.watch(contentV2StudyProvider);
      if (m == null || study == null || !m.hasExams) return const [];
      return study.examPapers(m);
    }, retry: (_, _) => null);

/// Does the module have papers? Never downloads anything. [count] null =
/// not known before the first opening.
typedef ExamEntry = ({bool any, int? count});

final examEntryProvider = FutureProvider.family<ExamEntry, int>((
  ref,
  moduleId,
) async {
  _afterSync(ref);
  final v1 = await ref.watch(assessStoreProvider).examIndex(moduleId);
  if (v1.isNotEmpty || !usesV2Assess(moduleId)) {
    return (any: v1.isNotEmpty, count: v1.length);
  }
  final m = await ref.watch(_v2ModuleProvider(moduleId).future);
  if (m == null || !m.hasExams) return (any: false, count: 0);
  final n = (await ref.watch(v2AssessStoreProvider).exams(moduleId))
      ?.papers
      .length;
  return (any: n != 0, count: n);
});

final practiceChapterProvider =
    FutureProvider.family<List<Map<String, dynamic>>, (int, String)>((
      ref,
      key,
    ) async {
      _afterSync(ref);
      final v1 = await ref
          .watch(assessStoreProvider)
          .practiceChapter(key.$1, key.$2);
      if (v1.isNotEmpty || !usesV2Assess(key.$1)) return v1;
      final m = await ref.watch(_v2ModuleProvider(key.$1).future);
      final study = ref.watch(contentV2StudyProvider);
      if (m == null || study == null) return const [];
      return study.practiceChapter(m, key.$2);
    }, retry: (_, _) => null);

final examPaperProvider = FutureProvider.family<Map<String, dynamic>?, int>((
  ref,
  paperId,
) {
  _afterSync(ref);
  if (isLocalAssessId(paperId)) {
    return ref.watch(v2AssessStoreProvider).paper(paperId);
  }
  return ref.watch(assessStoreProvider).examPaper(paperId);
});

final examAttemptsProvider = FutureProvider.family<List<ExamAttempt>, int>((
  ref,
  paperId,
) {
  _afterSync(ref);
  return ref.watch(assessStoreProvider).attempts(paperId);
});

final practiceProgressProvider =
    FutureProvider.family<Map<String, dynamic>, int>(
      (ref, practiceId) =>
          ref.watch(assessStoreProvider).practiceProgress(practiceId),
    );
