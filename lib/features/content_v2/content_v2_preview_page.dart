import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/content/content_v2.dart';
import '../../data/home/art_manifest.dart';
import '../../ui/fhemt/home/v2/chapter_art.dart';
import '../../ui/fhemt/models.dart' show asMap, asMaps;

/// Testers only (the server decides; the Me row shows for debug builds and the founder): the founder reads the
/// new Content V2 lessons straight from the server (get_my_content_v2) and
/// sees the new chapter pictures. Plain on purpose: a checking tool, not a
/// student screen. Needs SQL 139-146, the import, and the founder's account
/// in content_v2_testers (or a rollout percent).
class ContentV2PreviewPage extends ConsumerWidget {
  const ContentV2PreviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mods = ref.watch(contentV2ModulesProvider);
    final manifest = ref.watch(artManifestProvider).value ?? ArtManifest.empty;
    return Scaffold(
      appBar: AppBar(title: const Text('Content V2 preview (debug)')),
      body: ArtScope(
        manifest: manifest,
        loader: ref.watch(artLoaderProvider),
        child: mods.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _Msg('Could not read V2: $e'),
          data: (list) => list.isEmpty
              ? const _Msg('No V2 content for this account yet '
                  '(SQL 141 not run, nothing imported, or not a tester).')
              : ListView(
                  children: [
                    for (final m in list)
                      ExpansionTile(
                        key: ValueKey('v2-module-${m.id}'),
                        title: Text('Module ${m.id}  (rev ${m.rev})'),
                        subtitle: Text('${m.chapters.length} chapters'
                            '${m.hasExams ? ' + exams' : ''}'),
                        children: [
                          for (final c in [
                            ...m.chapters,
                            if (m.hasExams) const V2Chapter('exams', 0, 0),
                          ])
                            ListTile(
                              leading: SizedBox(
                                width: 52,
                                height: 52,
                                child: ChapterArt(
                                  subject: null,
                                  chapterId: c.number > 0 ? '${m.id}-ch${c.number}' : null,
                                ),
                              ),
                              title: Text(c.ref),
                              subtitle: Text('${c.lessons} lessons'),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _ChapterPage(m.id, c),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Msg extends StatelessWidget {
  const _Msg(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(text)));
}

/// the first language present (ar, fr, en order)
Map<String, dynamic> _pick(Object? i18n) {
  final m = asMap(i18n);
  for (final l in const ['ar', 'fr', 'en']) {
    if (m[l] != null) return asMap(m[l]);
  }
  return m.isEmpty ? const {} : asMap(m.values.first);
}

class _ChapterPage extends ConsumerWidget {
  const _ChapterPage(this.module, this.chapter);
  final int module;
  final V2Chapter chapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(contentV2ChapterProvider((module, chapter.ref)));
    final manifest = ref.watch(artManifestProvider).value ?? ArtManifest.empty;
    final cid = chapter.number > 0 ? '$module-ch${chapter.number}' : null;
    return Scaffold(
      appBar: AppBar(title: Text('$module ${chapter.ref}')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _Msg('Could not read the chapter: $e'),
        data: (p) {
          if (p['error'] != null) return _Msg('Server says: ${p['error']}');
          final lessons = asMaps(p['lessons']);
          final items = asMaps(p['items']);
          final skills = asMaps(p['skills']);
          return ArtScope(
            manifest: manifest,
            loader: ref.watch(artLoaderProvider),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (cid != null) ...[
                  SizedBox(
                    height: 124,
                    child: ChapterArt(subject: null, chapterId: cid, shape: ArtShape.wide),
                  ),
                  const SizedBox(height: 8),
                ],
                Text('${lessons.length} lessons, ${items.length} items '
                    '(sets/practice/exams/glossary), ${skills.length} skills'),
                for (final les in lessons)
                  ExpansionTile(
                    title: Text('${_pick(les['i18n'])['title'] ?? les['ref']}'),
                    subtitle: Text('${les['ref']}  v1_id ${les['v1_id'] ?? '-'}  '
                        '${asMaps(les['cards']).length} cards, '
                        '${asMaps(les['questions']).length} questions'),
                    children: [
                      for (final c in asMaps(les['cards']))
                        ListTile(
                          dense: true,
                          title: Text('${_pick(c['i18n'])['front'] ?? ''}'),
                          subtitle: Text('${_pick(c['i18n'])['back'] ?? ''}'),
                        ),
                      for (final q in asMaps(les['questions']))
                        ListTile(
                          dense: true,
                          title: Text('Q ${_pick(q['i18n'])['prompt'] ?? ''}'),
                          subtitle: Text(_options(q)),
                        ),
                    ],
                  ),
                if (items.isNotEmpty)
                  ExpansionTile(
                    title: Text('Items (${items.length})'),
                    children: [
                      for (final i in items)
                        ListTile(
                          dense: true,
                          title: Text('${i['kind']}  ${i['ref']}'),
                          subtitle: Text('v1_id ${i['v1_id'] ?? '-'}'),
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _options(Map<String, dynamic> q) {
    final opts = _pick(q['i18n'])['options'];
    final right = q['correct_index'];
    if (opts is! List) return '';
    return [
      for (var i = 0; i < opts.length; i++) '${i == right ? '✓' : '·'} ${opts[i]}',
    ].join('\n');
  }
}
