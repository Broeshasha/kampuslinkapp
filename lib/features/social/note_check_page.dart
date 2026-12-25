import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/assess/assess_models.dart' show pickText;
import '../../data/social/note_draft.dart';
import '../../data/social/notes.dart';
import '../../data/social/social_api.dart' show PhotoCheck;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'buddy_sheets.dart' show showSocialSheet;
import 'buddy_widgets.dart' show BigButton;
import 'note_camera_page.dart' show OnlyMeLine;
import 'notes_widgets.dart';

/// «Vérifie ta note»: every page once more, the order, the chapter, then
/// Publier or Garder en privé (public notes closed: only «Enregistrer»).
class NoteCheckPage extends ConsumerStatefulWidget {
  const NoteCheckPage({super.key});

  @override
  ConsumerState<NoteCheckPage> createState() => _NoteCheckPageState();
}

class _NoteCheckPageState extends ConsumerState<NoteCheckPage> {
  final _pages = PageController();
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _send(bool public) async {
    final n = ref.read(noteDraftProvider).pages.length;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.of(context);
    final s = NotesStrings.of(context);
    final a = await ref.read(noteDraftProvider.notifier).send(public: public);
    if (a.check == 'blocked') {
      unawaited(Analytics.log('note_refused', {'why': 'server'}));
      if (!mounted) return;
      // saved already, private: nothing is lost whatever the student answers
      final keep = await askYes(context, s.blockedAsk(n > 1 ? a.badPage : null), s.keepPrivate, no: s.change);
      if (!mounted) return;
      final draft = ref.read(noteDraftProvider.notifier);
      if (!keep) {
        await draft.dropBlocked();
        if (mounted && a.badPage != null) _pages.jumpToPage((a.badPage! - 1).clamp(0, n - 1));
        return;
      }
      draft.clear();
    }
    if (a.ok) {
      final shown = public && a.check == 'clean';
      unawaited(Analytics.log('note_posted', {'pages': n, 'public': shown ? 1 : 0}));
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(a.check == 'pending' ? s.noteChecking : s.sent(shown))));
      // camera and check both close; the note is in my library
      router.go('/home');
      unawaited(router.push('/notes/mine'));
    } else if (mounted) {
      showNoteError(context, a);
    }
  }

  Future<void> _chapter() async {
    final d = ref.read(noteDraftProvider);
    final lang = Localizations.localeOf(context).languageCode;
    final list = await ref.read(noteChaptersProvider(d.subject ?? FSubject.general).future).catchError((Object _) => const <Never>[]);
    if (!mounted) return;
    final s = NotesStrings.of(context);
    final got = await showSocialSheet<(String?, int?)>(
      context,
      Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(title: Text(s.noChapter), onTap: () => Navigator.pop(sheet, (null, null))),
            for (final c in list)
              ListTile(
                key: ValueKey('chapter-${c.number}'),
                title: Text('${c.number}. ${pickText(c.title, lang)}'),
                onTap: () => Navigator.pop(sheet, (pickText(c.title, lang), c.number)),
              ),
          ],
        ),
      ),
    );
    if (got == null || !mounted) return;
    final t = got.$1?.trim();
    ref.read(noteDraftProvider.notifier).setChapter(
      t == null || t.isEmpty ? null : (t.length > 80 ? t.substring(0, 80) : t),
      (got.$2 ?? 0) >= 1 && (got.$2 ?? 0) <= 99 ? got.$2 : null,
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: FhemtTheme.dark(),
    child: Builder(
      builder: (context) {
        final d = ref.watch(noteDraftProvider);
        final s = NotesStrings.of(context);
        return PopScope(
          canPop: !d.busy,
          child: FhemtFrame(
            phone: true,
            child: Scaffold(
              appBar: AppBar(title: Text(s.checkTitle), automaticallyImplyLeading: !d.busy),
              body: SafeArea(child: d.pages.isEmpty ? const SizedBox.shrink() : _body(context, d, s)),
            ),
          ),
        );
      },
    ),
  );

  Widget _body(BuildContext context, NoteDraft d, NotesStrings s) {
    final fc = context.fc;
    final at = _at.clamp(0, d.pages.length - 1);
    final public = ref.watch(notesPublicProvider);
    final nickname = ref.watch(myNicknameProvider);
    final subject = d.subject == null ? '' : FhemtStrings.of(context).subjectName(d.subject!);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.xs, KSpace.lg, KSpace.lg),
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(KRadius.card),
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.44,
                  child: ColoredBox(
                    color: fc.surfaceSunken,
                    child: Stack(
                      children: [
                        PageView.builder(
                          controller: _pages,
                          itemCount: d.pages.length,
                          onPageChanged: (i) => setState(() => _at = i),
                          itemBuilder: (_, i) => Image.memory(
                            d.pages[i].full,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                        PositionedDirectional(
                          top: KSpace.md,
                          start: KSpace.md,
                          child: _pill(d.public == null || !public ? subject : '$subject · ${d.public! ? s.public : s.private}'),
                        ),
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: IconButton(
                            key: const ValueKey('check-remove'),
                            tooltip: s.removePage,
                            onPressed: d.busy
                                ? null
                                : () {
                                    ref.read(noteDraftProvider.notifier).removePage(at);
                                    if (d.pages.length == 1) context.pop();
                                  },
                            icon: const CircleAvatar(
                              radius: 18,
                              backgroundColor: FPalette.scrim80,
                              child: Icon(Icons.delete_outline_rounded, size: 20, color: FPalette.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: KSpace.md),
              SizedBox(
                height: 68,
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  buildDefaultDragHandles: false,
                  itemCount: d.pages.length,
                  onReorderItem: (from, to) => ref.read(noteDraftProvider.notifier).movePage(from, to),
                  footer: d.full
                      ? null
                      : Semantics(
                          button: true,
                          label: s.addPage,
                          child: InkWell(
                            key: const ValueKey('check-add'),
                            onTap: d.busy ? null : () => context.pop(),
                            borderRadius: BorderRadius.circular(KRadius.chip),
                            child: Container(
                              width: 52,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(KRadius.chip),
                                border: Border.all(color: fc.textFaint),
                              ),
                              child: Icon(Icons.add_rounded, color: fc.textSoft),
                            ),
                          ),
                        ),
                  itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                    key: ObjectKey(d.pages[i]),
                    index: i,
                    enabled: !d.busy,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: KSpace.sm),
                      child: GestureDetector(
                        onTap: () => _pages.jumpToPage(i),
                        child: Container(
                          width: 52,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(KRadius.chip),
                            border: Border.all(color: i == at ? fc.brandText : fc.hairline, width: 2),
                          ),
                          child: Image.memory(
                            d.pages[i].thumb,
                            fit: BoxFit.cover,
                            semanticLabel: '${i + 1}',
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: KSpace.xs),
              Text(
                d.pages.length > 1 ? '${s.pagesOf(d.pages.length)} · ${s.reorder}' : s.pagesOf(d.pages.length),
                style: FType.small.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: KSpace.md),
              if (!public) const OnlyMeLine() else Container(
                padding: const EdgeInsets.all(KSpace.md),
                decoration: BoxDecoration(color: fc.tint(fc.warning, 0.16), borderRadius: BorderRadius.circular(KRadius.chip)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: fc.warning),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.checkFirst, style: FType.bodyStrong.copyWith(color: fc.warning)),
                          Text(s.checkBody, style: FType.small.copyWith(color: fc.text)),
                          Padding(
                            padding: const EdgeInsets.only(top: KSpace.xs),
                            child: Text(s.serverCheck, style: FType.small.copyWith(color: fc.textSoft)),
                          ),
                          if (nickname.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: KSpace.xs),
                              child: Text(s.nicknameLine(nickname), style: FType.small.copyWith(color: fc.textSoft)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                key: const ValueKey('check-chapter'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.bookmark_border_rounded, color: fc.textSoft),
                title: Text(d.chapter ?? s.chapter, style: FType.body.copyWith(color: fc.text)),
                trailing: Icon(Icons.expand_more_rounded, color: fc.textSoft),
                onTap: d.busy ? null : _chapter,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.md),
          child: Column(
            children: [
              if (d.busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.sm),
                  child: Text(
                    d.sent >= d.pages.length && d.public == true ? s.checking : s.sending((d.sent + 1).clamp(1, d.pages.length), d.pages.length),
                    style: FType.label.copyWith(color: fc.textSoft)),
                ),
              if (!public)
                BigButton(key: const ValueKey('check-save'), label: s.save, busy: d.busy, onTap: () => _send(false))
              else ...[
              BigButton(key: const ValueKey('check-publish'), label: s.publish, busy: d.busy, onTap: () => _send(true)),
              const SizedBox(height: KSpace.sm),
              OutlinedButton(
                key: const ValueKey('check-private'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: d.busy ? null : () => _send(false),
                child: Text(s.keepPrivate),
              ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _pill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: 3),
    decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
    child: Text(text, style: FType.label.copyWith(color: FPalette.white)),
  );
}
