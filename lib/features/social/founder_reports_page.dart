import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/social/media_client.dart';
import '../../data/social/social_api.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'notes_widgets.dart';

/// Eagle Eye > Reports (founder only, in English like the rest of Eagle Eye).
/// The server refuses everybody who is not the admin (SQL 204). A private
/// note can never be here.
final reportsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final a = await socialCall(ref.read(socialRpcProvider), 'admin_reports_list');
  if (!a.ok) throw StateError(a.error!);
  return [for (final i in (a.data['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
});

class FounderReportsPage extends ConsumerWidget {
  const FounderReportsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final v = ref.watch(reportsProvider);
    final items = v.value;
    return FhemtFrame(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(title: const Text('Eagle Eye: Reports')),
          body: RefreshIndicator(
            onRefresh: () async => ref.invalidate(reportsProvider),
            child: ListView(
              padding: const EdgeInsets.all(KSpace.lg),
              children: [
                if (items == null && v.hasError) const Text('Not available: only the founder account, and only online.'),
                if (items == null && !v.hasError) const Center(child: CircularProgressIndicator()),
                if (items != null && items.isEmpty)
                  Text('Nothing to check.', style: FType.body.copyWith(color: fc.textSoft)),
                for (final i in items ?? const <Map<String, dynamic>>[]) _Report(key: ValueKey('report-${i['id']}'), item: i),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Report extends ConsumerStatefulWidget {
  const _Report({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  ConsumerState<_Report> createState() => _ReportState();
}

class _ReportState extends ConsumerState<_Report> {
  bool _busy = false;

  Future<void> _decide(String action) async {
    if (action == 'remove' && !await askYes(context, 'Remove this photo for everyone, for ever?', 'Remove', no: 'Cancel')) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final a = await socialCall(ref.read(socialRpcProvider), 'admin_report_resolve', {
      'p_kind': widget.item['kind'],
      'p_item': widget.item['id'],
      'p_action': action,
    });
    if (!mounted) return;
    setState(() => _busy = false);
    final paused = a.data['paused_until'] != null;
    showNoteLine(
      context,
      !a.ok
          ? 'Not done (${a.error}). Try again.'
          : action == 'restore'
          ? 'Visible again.'
          : paused
          ? 'Removed. Second time: this account cannot post in public for 14 days.'
          : 'Removed.',
    );
    ref.invalidate(reportsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final i = widget.item;
    final pages = (i['pages'] as num?)?.toInt() ?? 1;
    final soft = FType.small.copyWith(color: fc.textSoft);
    return Card(
      margin: const EdgeInsets.only(bottom: KSpace.lg),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${i['kind']} · ${i['state'] == 'hidden' ? 'HIDDEN' : 'still visible'} · ${i['reports']} reports',
              style: FType.bodyStrong.copyWith(color: i['state'] == 'hidden' ? fc.danger : fc.text),
            ),
            Text('Reasons: ${(i['reasons'] as List? ?? const []).join(', ')}', style: soft),
            Text('Nickname: ${i['u']} · removed before: ${i['removed_before'] ?? 0}', style: soft),
            const SizedBox(height: KSpace.sm),
            SizedBox(
              height: 360,
              child: PageView.builder(
                itemCount: pages,
                itemBuilder: (_, p) => InteractiveViewer(
                  child: NotePhoto(photo: PhotoRef('${i['id']}', p + 1, kind: '${i['kind']}'), pages: pages, fit: BoxFit.contain),
                ),
              ),
            ),
            if (pages > 1) Text('Swipe: $pages pages', textAlign: TextAlign.center, style: soft),
            const SizedBox(height: KSpace.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('report-restore'),
                    onPressed: _busy ? null : () => _decide('restore'),
                    child: const Text('Restore'),
                  ),
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('report-remove'),
                    style: FhemtColors.mainButton(fc.danger),
                    onPressed: _busy ? null : () => _decide('remove'),
                    child: const Text('Remove'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
