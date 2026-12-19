import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/providers.dart' show appDatabaseProvider;
import '../../data/video/video_policy.dart';
import '../../data/video/video_providers.dart';
import '../../ui/fhemt/tokens.dart';
import '../brain/founder_brain_page.dart' show brainInspectorAllowedProvider;
import 'video_strings.dart';

final _videoCacheSizeProvider = FutureProvider.autoDispose<int>((ref) => ref.read(videoCacheProvider).sizeBytes());

/// Settings: "Clear video cache" (only when videos exist or something is cached).
class ClearVideoCacheTile extends ConsumerWidget {
  const ClearVideoCacheTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(_videoCacheSizeProvider).value ?? 0;
    if (ref.watch(videoLibraryNowProvider).isEmpty && size == 0) return const SizedBox.shrink();
    final s = VideoStrings.of(context);
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.md),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('video-clear-cache'),
          leading: Icon(Icons.video_settings_rounded, color: fc.textSoft),
          title: Text(s.clearCache, style: FType.bodyStrong.copyWith(color: fc.text)),
          subtitle: Text(s.cacheInfo((size / (1024 * 1024)).round()), style: FType.small.copyWith(color: fc.textSoft)),
          onTap: () async {
            await ref.read(videoCacheProvider).clear();
            ref.invalidate(_videoCacheSizeProvider);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.cacheCleared)));
            }
          },
        ),
      ),
    );
  }
}

/// Answers on this phone in the last 30 days that did not come from
/// "Practice this" (brain events; empty when the brain is off).
final _answersWithoutVideoProvider = FutureProvider.autoDispose<({int n, int right})>((ref) async {
  final db = ref.read(appDatabaseProvider);
  final since = DateTime.now().subtract(const Duration(days: 30)).toUtc().millisecondsSinceEpoch;
  final row = await db.customSelect(
    "select count(*) as n, coalesce(sum(case when correct then 1 else 0 end), 0) as r "
    "from brain_events where kind = 'answer' and source <> 'free' and at_ms >= ?",
    variables: [Variable.withInt(since)],
  ).getSingle();
  return (n: row.read<int>('n'), right: row.read<int>('r'));
});

/// /founder/videos: counts only, THIS phone (no names, nothing from other
/// students). The whole-app numbers come from the brain nightly job later
/// (design in docs/claude/ADVISOR_VIDEOS_PHASE_D.md, not built: kl-brain
/// already stores the 'video' events).
class FounderVideosPage extends ConsumerWidget {
  const FounderVideosPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kDebugMode && !ref.watch(brainInspectorAllowedProvider)) {
      return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    }
    final h = ref.watch(videoHistoryProvider);
    final c = h.counts;
    final lib = ref.watch(videoLibraryNowProvider);
    final without = ref.watch(_answersWithoutVideoProvider).value;
    final size = ref.watch(_videoCacheSizeProvider).value ?? 0;
    String pct(int a, int b) => b == 0 ? '-' : '${(100 * a / b).round()} %';
    final rows = <(String, String)>[
      ('Switch (v2/video/config.json)', ref.watch(videoSwitchProvider) ? 'on' : 'off'),
      ('Catalog path', videoBasePath),
      ('Modules with videos', '${lib.byModule.length}'),
      ('Videos in catalog', '${lib.all.length}'),
      ('Videos started', '${c.starts}'),
      ('Completed', '${c.completes} (${pct(c.completes, c.starts)})'),
      ('Reached 25 / 50 / 75 %', '${c.q25} / ${c.q50} / ${c.q75}'),
      ('Skips (< 2 s)', '${c.skips}'),
      ('Unmuted', '${c.unmutes}'),
      ('Practice after a video', '${c.practiceRuns} runs, ${c.practiceRight}/${c.practiceAnswers} right (${pct(c.practiceRight, c.practiceAnswers)})'),
      ('Answers without a video (30 d, brain)',
          without == null ? '...' : '${without.right}/${without.n} right (${pct(without.right, without.n)})'),
      ('Different videos seen', '${h.items.values.where((s) => s.seen).length}'),
      ('Cache on disk', '${(size / (1024 * 1024)).toStringAsFixed(1)} MB (max ${videoCacheBudget(videoFreeBytes) ~/ (1024 * 1024)} MB)'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Videos (founder)')),
      body: ListView(
        key: const ValueKey('founder-videos'),
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          Text('This phone only. Counts, no names.', style: FType.small.copyWith(color: context.fc.textSoft)),
          const SizedBox(height: KSpace.md),
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(k, style: FType.body)),
                  const SizedBox(width: KSpace.md),
                  Flexible(child: Text(v, style: FType.bodyStrong, textAlign: TextAlign.end)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
