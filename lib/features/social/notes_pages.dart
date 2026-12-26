import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/notes.dart';
import '../../data/social/social_api.dart' show PhotoCheck;
import '../../ui/fhemt/buddy_strings.dart' show BuddyStrings;
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import '../profile/profile_page.dart' show avatarFor;
import 'buddy_sheets.dart' show showSocialSheet;
import 'note_camera_page.dart' show noteTitle;
import 'notes_feed.dart';
import 'notes_widgets.dart';

String folderPath(FSubject s, {String? user}) =>
    '/notes/folder/${s.name}${user == null ? '' : '?u=${Uri.encodeQueryComponent(user)}'}';

/// Home: «Notes des élèves», 3 yellow folders of my stream + «Voir le fil».
class NotesHomeShelf extends ConsumerWidget {
  const NotesHomeShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(notesPublicProvider)) return const SizedBox.shrink();
    final folders = ref.watch(notesHomeProvider).value ?? const <NoteFolder>[];
    if (folders.isEmpty) return const SizedBox.shrink();
    void feed(FSubject? subject) {
      ref.read(reelsNotesSideProvider.notifier).notes(true);
      ref.read(notesFeedProvider.notifier).setFilter(FeedFilter(subject: subject));
      context.go('/reels-tab');
    }

    final s = NotesStrings.of(context);
    return Padding(
      key: const ValueKey('home-notes'),
      padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(s.studentsNotes, style: FType.headline.copyWith(color: context.fc.text))),
              TextButton(key: const ValueKey('home-notes-feed'), onPressed: () => feed(null), child: Text(s.seeFeed)),
            ],
          ),
          FolderGrid(folders: folders.take(3).toList(), iconWidth: 64, onOpen: (f) => feed(f.subject)),
        ],
      ),
    );
  }
}

/// Mon profil: «Ma bibliothèque», the first 3 folders + «Tout voir».
class NotesProfileSection extends ConsumerWidget {
  const NotesProfileSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(notesOnProvider)) return const SizedBox.shrink();
    final s = NotesStrings.of(context);
    final fc = context.fc;
    final mine = ref.watch(myFoldersProvider('all')).value;
    return Padding(
      key: const ValueKey('me-notes'),
      padding: const EdgeInsets.only(bottom: KSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(s.library, style: FType.headline.copyWith(color: fc.text))),
              TextButton(
                key: const ValueKey('me-notes-all'),
                onPressed: () => context.push('/notes/mine'),
                child: Text(mine == null || mine.folders.isEmpty ? s.newNote : s.seeAll),
              ),
            ],
          ),
          if (mine != null && mine.folders.isNotEmpty)
            FolderGrid(
              folders: mine.folders.take(3).toList(),
              iconWidth: 64,
              locks: ref.watch(notesPublicProvider),
              onOpen: (f) => context.push(folderPath(f.subject)),
            )
          else
            Text(s.libraryEmptyBody, style: FType.small.copyWith(color: fc.textSoft)),
        ],
      ),
    );
  }
}

/// «Ma bibliothèque».
class MyNotesPage extends ConsumerStatefulWidget {
  const MyNotesPage({super.key});

  @override
  ConsumerState<MyNotesPage> createState() => _MyNotesPageState();
}

class _MyNotesPageState extends ConsumerState<MyNotesPage> {
  String _choice = 'all';

  @override
  Widget build(BuildContext context) {
    final public = ref.watch(notesPublicProvider); // off = every note is private: no filter, no locks
    final filter = public ? _choice : 'all';
    final s = NotesStrings.of(context);
    final fc = context.fc;
    final v = ref.watch(myFoldersProvider(filter));
    final d = v.value;
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.library),
          actions: [
            if (d != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: KSpace.lg),
                child: Center(child: Text(s.notes(d.total), style: FType.small.copyWith(color: fc.textSoft))),
              ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('library-new'),
          backgroundColor: fc.brand,
          foregroundColor: FPalette.white,
          onPressed: () => openNoteCamera(context),
          icon: const Icon(Icons.add_rounded),
          label: Text(s.newNote),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.sm, KSpace.md, 96),
          children: [
            if (public) Wrap(
              spacing: KSpace.sm,
              children: [
                for (final f in const ['all', 'public', 'private'])
                  ChoiceChip(
                    key: ValueKey('library-$f'),
                    label: Text(s.filter(f)),
                    selected: filter == f,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _choice = f),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.md),
            if (d == null)
              Padding(
                padding: const EdgeInsets.all(KSpace.xl),
                child: v.hasError
                    ? _Retry(error: v.error, onTap: () => ref.invalidate(myFoldersProvider(filter)))
                    : const Center(child: CircularProgressIndicator()),
              )
            else if (d.folders.isEmpty)
              FhemtEmptyState(art: EmptyArt.empty, title: s.libraryEmpty, body: s.libraryEmptyBody, compact: true)
            else ...[
              FolderGrid(
                folders: d.folders,
                locks: public,
                subOf: (f) => public && filter == 'all' && f.private > 0
                    ? '${s.notes(f.count)} · ${s.privateN(f.private)}'
                    : s.notes(f.count),
                onOpen: (f) => context.push('/notes/folder/${f.subject.name}?f=$filter'),
              ),
              const SizedBox(height: KSpace.md),
              Container(
                padding: const EdgeInsets.all(KSpace.md),
                decoration: BoxDecoration(color: fc.surface, borderRadius: BorderRadius.circular(KRadius.chip)),
                child: Text(public ? s.lockLine : s.onlyMeLine, style: FType.small.copyWith(color: fc.textSoft)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.error, required this.onTap});
  final Object? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = NotesStrings.of(context);
    final code = error is SocialError ? (error! as SocialError).code : 'offline';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(s.error(code), textAlign: TextAlign.center, style: FType.body.copyWith(color: context.fc.textSoft)),
        if (code != 'not_found') TextButton(onPressed: onTap, child: Text(s.retry)),
      ],
    );
  }
}

/// One folder: «sara › SVT», grid or list, by chapter. Mine: hold a note to
/// change or delete it.
class NotesFolderPage extends ConsumerStatefulWidget {
  const NotesFolderPage({super.key, required this.subject, this.user, this.filter = 'all'});

  final FSubject subject;
  final String? user;
  final String filter;

  @override
  ConsumerState<NotesFolderPage> createState() => _NotesFolderPageState();
}

class _NotesFolderPageState extends ConsumerState<NotesFolderPage> {
  bool _grid = true;

  FolderKey get _key => (user: widget.user, subject: widget.subject, filter: widget.filter);

  void _open(Note n) => context.push('/notes/n/${n.id}');

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final v = ref.watch(folderNotesProvider(_key));
    final notes = v.value;
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              Flexible(
                child: Text(
                  widget.user == null ? s.library : BuddyStrings.nick(widget.user!),
                  overflow: TextOverflow.ellipsis,
                  style: FType.body.copyWith(color: fc.textSoft),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: fc.textSoft),
              const FolderIcon(width: 22),
              const SizedBox(width: KSpace.xs),
              Flexible(
                child: Text(
                  FhemtStrings.of(context).subjectName(widget.subject),
                  overflow: TextOverflow.ellipsis,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
        ),
        body: notes == null
            ? Center(
                child: v.hasError
                    ? _Retry(error: v.error, onTap: () => ref.invalidate(folderNotesProvider(_key)))
                    : const CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.xl),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('${s.notes(notes.length)} · ${s.byChapter}', style: FType.small.copyWith(color: fc.textSoft)),
                      ),
                      for (final g in const [true, false])
                        IconButton(
                          key: ValueKey(g ? 'folder-grid' : 'folder-list'),
                          tooltip: g ? s.grid : s.list,
                          isSelected: _grid == g,
                          color: _grid == g ? fc.brandText : fc.textSoft,
                          onPressed: () => setState(() => _grid = g),
                          icon: Icon(g ? Icons.grid_view_rounded : Icons.view_list_rounded),
                        ),
                    ],
                  ),
                  if (_grid) _gridView(notes) else for (final n in notes) _row(n),
                  if (widget.user != null)
                    Padding(
                      padding: const EdgeInsets.only(top: KSpace.lg),
                      child: Text(s.unverifiedPhotos, style: FType.small.copyWith(color: fc.textSoft)),
                    ),
                ],
              ),
      ),
    );
  }

  String _title(Note n) =>
      [if (n.chapterNo != null) NotesStrings.of(context).chapterNo(n.chapterNo!), ?n.chapter].join(' ').trim();

  Widget _gridView(List<Note> notes) => Column(
    children: [
      for (var i = 0; i < notes.length; i += 3)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var k = i; k < i + 3; k++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: KSpace.sm, bottom: KSpace.md),
                  child: k < notes.length ? _tile(notes[k]) : null,
                ),
              ),
          ],
        ),
    ],
  );

  Widget _tile(Note n) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final title = _title(n);
    final public = ref.watch(notesPublicProvider);
    return InkWell(
      key: ValueKey('tile-${n.id}'),
      onTap: () => _open(n),
      onLongPress: n.mine ? () => _change(n) : null,
      borderRadius: BorderRadius.circular(KRadius.chip),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 132,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KRadius.chip),
              border: Border.all(color: fc.hairline),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                NotePhoto(photo: n.page(1, thumb: true), label: title),
                PositionedDirectional(
                  end: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
                    child: Text(s.pagesShort(n.pages), style: FType.small.copyWith(color: FPalette.white)),
                  ),
                ),
                if (n.mine && (public && !n.public || n.hidden))
                  PositionedDirectional(
                    start: 6,
                    top: 6,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: FPalette.scrim80,
                      child: Icon(n.hidden ? Icons.visibility_off_rounded : (n.checking ? Icons.hourglass_top_rounded : Icons.lock_rounded), size: 14, color: FPalette.white),
                    ),
                  ),
              ],
            ),
          ),
          if (title.isNotEmpty)
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: FType.label.copyWith(color: fc.text)),
          if (public) Text(s.reactions(n.reactions), style: FType.small.copyWith(color: fc.textSoft)),
        ],
      ),
    );
  }

  Widget _row(Note n) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final title = _title(n);
    final public = ref.watch(notesPublicProvider);
    return ListTile(
      key: ValueKey('row-${n.id}'),
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(width: 40, height: 48, child: NotePhoto(photo: n.page(1, thumb: true))),
      ),
      title: Text(
        title.isEmpty ? FhemtStrings.of(context).subjectName(n.subject) : title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: FType.bodyStrong.copyWith(color: fc.text),
      ),
      subtitle: Text(public ? '${s.pagesShort(n.pages)} · ${s.reactions(n.reactions)}' : s.pagesShort(n.pages), style: FType.small.copyWith(color: fc.textSoft)),
      trailing: public && n.mine && !n.public ? Icon(n.checking ? Icons.hourglass_top_rounded : Icons.lock_rounded, size: 18, color: fc.textSoft) : null,
      onTap: () => _open(n),
      onLongPress: n.mine ? () => _change(n) : null,
    );
  }

  Future<void> _change(Note n) => showNoteChange(context, ref, n);
}

/// Mine: public / private (only while public notes are open), delete.
Future<bool> showNoteChange(BuildContext context, WidgetRef ref, Note n) async {
  final s = NotesStrings.of(context);
  final fc = context.fc;
  final public = ref.read(notesPublicProvider);
  final line = n.hidden
      ? s.hiddenLine
      : !public
      ? null
      : n.blocked
      ? s.blockedLine(n.pages > 1 ? n.badPage : null)
      : n.checking
      ? s.noteChecking
      : null;
  final open = n.public || n.checking; // public, or on its way
  final act = await showSocialSheet<String>(
    context,
    Builder(
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (line != null)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: Text(line, style: FType.body.copyWith(color: fc.textSoft)),
            ),
          if (!n.hidden && !n.blocked && (public || open)) // closed: only back to private
            ListTile(
              key: const ValueKey('change-public'),
              leading: Icon(open ? Icons.lock_outline_rounded : Icons.public_rounded, color: fc.text),
              title: Text(open ? s.makePrivate : s.makePublic, style: FType.bodyStrong.copyWith(color: fc.text)),
              subtitle: open ? null : Text(s.checkBody, style: FType.small.copyWith(color: fc.textSoft)),
              onTap: () => Navigator.pop(sheet, 'public'),
            ),
          ListTile(
            key: const ValueKey('change-delete'),
            leading: Icon(Icons.delete_outline_rounded, color: fc.danger),
            title: Text(s.delete, style: FType.bodyStrong.copyWith(color: fc.danger)),
            onTap: () => Navigator.pop(sheet, 'delete'),
          ),
        ],
      ),
    ),
  );
  if (act == null || !context.mounted) return false;
  if (act == 'delete' && !await askYes(context, s.deleteAsk, s.delete)) return false;
  final actions = ref.read(noteActionsProvider);
  final a = act == 'delete' ? await actions.delete(n) : await actions.setPublic(n, !open);
  if (context.mounted) {
    if (a.check == 'blocked') {
      showNoteLine(context, s.blockedLine(n.pages > 1 ? a.badPage : null));
    } else if (a.check == 'pending') {
      showNoteLine(context, s.noteChecking);
    } else {
      showNoteError(context, a);
    }
  }
  return a.ok && act == 'delete';
}

/// One note, full size: pages side by side, two fingers to zoom.
class NoteViewPage extends ConsumerStatefulWidget {
  const NoteViewPage({super.key, required this.id, this.page = 1});

  final String id;
  final int page;

  @override
  ConsumerState<NoteViewPage> createState() => _NoteViewPageState();
}

class _NoteViewPageState extends ConsumerState<NoteViewPage> {
  late final _pages = PageController(initialPage: widget.page - 1);
  late int _at = widget.page - 1;
  Note? _shown;

  @override
  void initState() {
    super.initState();
    unawaited(Analytics.log('note_opened'));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _react(Note n, Reaction? r) async {
    setState(() => _shown = n.reacted(r));
    final a = await ref.read(noteActionsProvider).react(n, r);
    if (!mounted) return;
    if (!a.ok) setState(() => _shown = n);
    showNoteError(context, a);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: FhemtTheme.dark(),
    child: Builder(
      builder: (context) {
        final s = NotesStrings.of(context);
        final v = ref.watch(openNoteProvider(widget.id));
        final n = _shown ?? v.value;
        final public = ref.watch(notesPublicProvider);
        return FhemtFrame(
          phone: true,
          child: Scaffold(
            appBar: AppBar(
              title: n == null ? null : Text(noteTitle(context, n), maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (n != null)
                  IconButton(
                    key: const ValueKey('view-more'),
                    tooltip: n.mine ? MaterialLocalizations.of(context).showMenuTooltip : s.more,
                    onPressed: () async {
                      final gone = n.mine
                          ? await showNoteChange(context, ref, n)
                          : await showReportOrBlock(context, ref, note: n, nickname: n.nickname);
                      if (!context.mounted) return;
                      if (gone) {
                        context.pop();
                      } else if (n.mine) {
                        ref.invalidate(openNoteProvider(widget.id));
                      }
                    },
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
              ],
            ),
            body: n == null
                ? Center(
                    child: v.hasError
                        ? _Retry(error: v.error, onTap: () => ref.invalidate(openNoteProvider(widget.id)))
                        : const CircularProgressIndicator(),
                  )
                : SafeArea(
                    child: Column(
                      children: [
                        Expanded(
                          child: Stack(
                            children: [
                              PageView.builder(
                                controller: _pages,
                                itemCount: n.pages,
                                onPageChanged: (i) => setState(() => _at = i),
                                itemBuilder: (_, i) => InteractiveViewer(
                                  maxScale: 5,
                                  child: NotePhoto(photo: n.page(i + 1), pages: n.pages, fit: BoxFit.contain, label: noteTitle(context, n)),
                                ),
                              ),
                              if (public)
                                PositionedDirectional(
                                  end: KSpace.xs,
                                  bottom: KSpace.md,
                                  child: ReactionColumn(note: n, onChanged: (r) => unawaited(_react(n, r))),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(KSpace.md),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  n.hidden
                                      ? s.hiddenLine
                                      : n.mine && !public
                                      ? s.onlyMe
                                      : n.mine
                                      ? (n.checking ? s.inCheck : n.public ? s.public : s.private)
                                      : '${BuddyStrings.nick(n.nickname)} · ${s.unverified}',
                                  style: FType.small.copyWith(color: context.fc.textSoft),
                                ),
                              ),
                              Text(
                                '${(_at + 1).clamp(1, n.pages)}/${n.pages}',
                                textDirection: TextDirection.ltr,
                                style: FType.number(15, color: context.fc.text),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      },
    ),
  );
}

/// Another student: nickname, stream, 3 numbers, «Suivre», public folders.
class StudentPublicPage extends ConsumerWidget {
  const StudentPublicPage({super.key, required this.nickname});

  final String nickname;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final v = ref.watch(studentPageProvider(nickname));
    final p = v.value;
    Widget number(IconData icon, Color color, int n, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(KSpace.md),
        decoration: BoxDecoration(color: fc.surface, borderRadius: BorderRadius.circular(KRadius.card)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: color),
            Text('$n', style: FType.number(22, color: fc.text)),
            Text(label, style: FType.small.copyWith(color: fc.textSoft)),
          ],
        ),
      ),
    );
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(
          actions: [
            if (p != null && !p.mine)
              IconButton(
                key: const ValueKey('student-more'),
                tooltip: s.more,
                onPressed: () async {
                  if (await showReportOrBlock(context, ref, nickname: p.nickname) && context.mounted) context.pop();
                },
                icon: const Icon(Icons.more_horiz_rounded),
              ),
          ],
        ),
        body: p == null
            ? Center(
                child: v.hasError
                    ? _Retry(error: v.error, onTap: () => ref.invalidate(studentPageProvider(nickname)))
                    : const CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.xl),
                children: [
                  Row(
                    children: [
                      FhemtAvatar(id: avatarFor(p.nickname), size: 84),
                      const SizedBox(width: KSpace.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(BuddyStrings.nick('@${p.nickname}'), style: FType.title.copyWith(color: fc.text)),
                            Text(
                              [?BuddyStrings.of(context).stream(p.stream), BuddyStrings.of(context).promo].join(' · '),
                              style: FType.small.copyWith(color: fc.textSoft),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: KSpace.lg),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        number(Icons.local_fire_department_rounded, fc.flame, p.streak, s.streak),
                        const SizedBox(width: KSpace.sm),
                        number(Icons.check_circle_outline_rounded, fc.success, p.lessons, s.lessons),
                        const SizedBox(width: KSpace.sm),
                        p.followers == null
                            ? number(Icons.description_outlined, fc.brandText, p.notes, s.notesLabel)
                            : number(Icons.people_outline_rounded, fc.brandText, p.followers!, s.followers),
                      ],
                    ),
                  ),
                  if (p.canFollow) ...[
                    const SizedBox(height: KSpace.md),
                    FilledButton(
                      key: const ValueKey('student-follow'),
                      style: p.following
                          ? FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: fc.surface, foregroundColor: fc.text)
                          : FhemtColors.mainButton(fc.brand, minimumSize: const Size.fromHeight(52)),
                      onPressed: () async {
                        if (!p.following) unawaited(Analytics.log('social_follow'));
                        final a = await ref.read(noteActionsProvider).follow(p.nickname, !p.following);
                        if (context.mounted) showNoteError(context, a);
                      },
                      child: Text(p.following ? s.followed : s.follow),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(s.noLists, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
                  ],
                  const SizedBox(height: KSpace.xl),
                  Text(s.foldersOf(p.nickname), style: FType.headline.copyWith(color: fc.text)),
                  const SizedBox(height: KSpace.sm),
                  FolderGrid(folders: p.folders, onOpen: (f) => context.push(folderPath(f.subject, user: p.nickname))),
                  const SizedBox(height: KSpace.md),
                  Text(s.unverifiedPhotos, style: FType.small.copyWith(color: fc.textSoft)),
                ],
              ),
      ),
    );
  }
}
