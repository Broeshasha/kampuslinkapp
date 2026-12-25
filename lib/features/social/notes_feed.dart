import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/buddy.dart' show socialNowProvider;
import '../../data/social/notes.dart';
import '../../ui/fhemt/buddy_strings.dart' show BuddyStrings;
import '../../ui/fhemt/empty_state.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import '../profile/profile_page.dart' show avatarFor;
import '../video/video_pages.dart' show ReelsTabPage;
import 'note_camera_page.dart' show noteTitle;
import 'notes_widgets.dart';

/// Open the camera for a note.
void openNoteCamera(BuildContext context) => context.push('/notes/new');

/// Which side of the Reels tab is open (kept while the app runs). Home's
/// «Voir le fil» sets it before it opens the tab.
class ReelsSide extends Notifier<bool> {
  @override
  bool build() => false;
  void notes(bool on) => state = on;
}

final reelsNotesSideProvider = NotifierProvider<ReelsSide, bool>(ReelsSide.new);

/// The Reels tab. Switch social_notes_public off = exactly the tab as before. On = a
/// small «Reels | Notes» switch above it.
class ReelsNotesTab extends ConsumerWidget {
  const ReelsNotesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(notesPublicProvider)) return const ReelsTabPage();
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final notes = ref.watch(reelsNotesSideProvider);
    Widget side(String text, bool isNotes) => Semantics(
      button: true,
      selected: notes == isNotes,
      child: Material(
        color: notes == isNotes ? fc.brand : FPalette.clear,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(isNotes ? 'side-notes' : 'side-reels'),
          onTap: () => ref.read(reelsNotesSideProvider.notifier).notes(isNotes),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 64),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: Text(text, style: FType.label.copyWith(color: notes == isNotes ? FPalette.white : fc.textSoft)),
          ),
        ),
      ),
    );
    return ColoredBox(
      color: fc.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            FhemtFrame(
              phone: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.xs, KSpace.xs, 0),
                child: Row(
                  children: [
                    Material(
                      color: fc.surface,
                      borderRadius: BorderRadius.circular(KRadius.card),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [side(FhemtStrings.of(context).tabReels, false), side(s.tabNotes, true)],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (notes)
                      IconButton.filled(
                        key: const ValueKey('notes-add'),
                        tooltip: s.share,
                        style: IconButton.styleFrom(
                          backgroundColor: fc.brand,
                          foregroundColor: FPalette.white,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => openNoteCamera(context),
                        icon: const Icon(Icons.add_rounded),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: notes ? const NotesFeedView() : const ReelsTabPage(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The feed: one note per screen, swipe up for the next one.
class NotesFeedView extends ConsumerStatefulWidget {
  const NotesFeedView({super.key});

  @override
  ConsumerState<NotesFeedView> createState() => _NotesFeedViewState();
}

class _NotesFeedViewState extends ConsumerState<NotesFeedView> {
  final _page = PageController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(notesFeedProvider).notes.isEmpty) {
        unawaited(ref.read(notesFeedProvider.notifier).more());
      }
    });
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _filter(FeedFilter f) {
    ref.read(notesFeedProvider.notifier).setFilter(f);
    if (_page.hasClients) _page.jumpToPage(0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = NotesStrings.of(context);
    final f = FhemtStrings.of(context);
    final feed = ref.watch(notesFeedProvider);
    final now = ref.read(notesFeedProvider.notifier).filter;
    Widget chip(String key, String label, FeedFilter to) => Padding(
      padding: const EdgeInsetsDirectional.only(end: KSpace.sm),
      child: ChoiceChip(
        key: ValueKey('feed-$key'),
        label: Text(label),
        selected: now == to,
        showCheckmark: false,
        onSelected: (_) => _filter(to),
      ),
    );
    return FhemtFrame(
      phone: true,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
              children: [
                chip('all', s.all, const FeedFilter()),
                if (ref.watch(followOnProvider)) chip('following', s.following, const FeedFilter(who: 'following')),
                chip('stream', s.myStream, const FeedFilter(who: 'stream')),
                for (final x in ref.watch(noteSubjectsProvider)) chip(x.name, f.subjectName(x), FeedFilter(subject: x)),
              ],
            ),
          ),
          Expanded(child: _list(context, feed, s)),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, NotesFeed feed, NotesStrings s) {
    if (feed.notes.isEmpty) {
      if (feed.error != null) {
        return FhemtEmptyState(
          art: EmptyArt.offline,
          title: s.error(feed.error!),
          actionLabel: s.retry,
          onAction: () => unawaited(ref.read(notesFeedProvider.notifier).refresh()),
        );
      }
      if (!feed.done) return const Center(child: CircularProgressIndicator());
      return FhemtEmptyState(
        art: EmptyArt.empty,
        title: s.feedEmpty,
        body: s.feedEmptyBody,
        actionLabel: s.share,
        onAction: () => openNoteCamera(context),
      );
    }
    final count = feed.notes.length + 1;
    return RefreshIndicator(
      onRefresh: () => ref.read(notesFeedProvider.notifier).refresh(),
      child: PageView.builder(
        key: const ValueKey('notes-pager'),
        controller: _page,
        scrollDirection: Axis.vertical,
        itemCount: count,
        onPageChanged: (i) {
          if (i >= feed.notes.length - 3) unawaited(ref.read(notesFeedProvider.notifier).more());
        },
        itemBuilder: (context, i) => i < feed.notes.length
            ? NoteCard(key: ValueKey('note-${feed.notes[i].id}'), note: feed.notes[i])
            : Center(
                child: feed.error != null
                    ? TextButton(
                        onPressed: () => unawaited(ref.read(notesFeedProvider.notifier).more()),
                        child: Text(s.retry),
                      )
                    : feed.done
                    ? Text(s.feedEnd, style: FType.body.copyWith(color: context.fc.textSoft))
                    : const CircularProgressIndicator(),
              ),
      ),
    );
  }
}

/// One note: who (nickname, stream), the pages, the reactions.
class NoteCard extends ConsumerStatefulWidget {
  const NoteCard({super.key, required this.note});

  final Note note;

  @override
  ConsumerState<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends ConsumerState<NoteCard> {
  int _at = 0;

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final stream = BuddyStrings.of(context).stream(n.stream);
    final when = n.at == null ? null : s.ago(n.at!, ref.read(socialNowProvider)());
    Widget pill(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
      child: Text(text, style: FType.label.copyWith(color: FPalette.white)),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(KSpace.lg, KSpace.xs, KSpace.lg, KSpace.sm + MediaQuery.paddingOf(context).bottom),
      child: Material(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(KSpace.md, KSpace.sm, 0, KSpace.sm),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const ValueKey('note-author'),
                      onTap: () => context.push('/u/${Uri.encodeComponent(n.nickname)}'),
                      borderRadius: BorderRadius.circular(KRadius.chip),
                      child: Row(
                        children: [
                          FhemtAvatar(id: avatarFor(n.nickname), size: 38),
                          const SizedBox(width: KSpace.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  BuddyStrings.nick(n.nickname),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FType.bodyStrong.copyWith(color: fc.text),
                                ),
                                Text(
                                  [?stream, ?when].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: FType.small.copyWith(color: fc.textSoft),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!n.mine) FollowButton(nickname: n.nickname, following: n.following),
                  if (!n.mine)
                    IconButton(
                      key: const ValueKey('note-more'),
                      tooltip: s.more,
                      onPressed: () => unawaited(showReportOrBlock(context, ref, note: n, nickname: n.nickname)),
                      icon: Icon(Icons.more_horiz_rounded, color: fc.text),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(KRadius.card),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // page 1 = the small photo that came with the feed; the
                      // other pages are asked only when the student goes there
                      PageView.builder(
                        key: ValueKey('pages-${n.id}'),
                        itemCount: n.pages,
                        onPageChanged: (i) => setState(() => _at = i),
                        itemBuilder: (_, i) => GestureDetector(
                          onTap: () => context.push('/notes/n/${n.id}?p=${i + 1}'),
                          child: NotePhoto(
                            photo: n.page(i + 1, thumb: i == 0),
                            pages: n.pages,
                            label: noteTitle(context, n),
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        top: KSpace.md,
                        start: KSpace.md,
                        end: KSpace.md,
                        child: IgnorePointer(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Align(alignment: AlignmentDirectional.topStart, child: pill(s.unverified)),
                              ),
                              const SizedBox(width: KSpace.sm),
                              if (n.pages > 1) pill('${_at + 1}/${n.pages}'),
                            ],
                          ),
                        ),
                      ),
                      PositionedDirectional(
                        end: KSpace.xs,
                        bottom: KSpace.md,
                        child: ReactionColumn(
                          note: n,
                          onChanged: (r) async {
                            if (r != null) unawaited(Analytics.log('note_reaction', {'r': r.name}));
                            final a = await ref.read(noteActionsProvider).react(n, r);
                            if (context.mounted) showNoteError(context, a);
                          },
                        ),
                      ),
                      if (n.pages > 1)
                        PositionedDirectional(
                          start: 0,
                          end: 70,
                          bottom: KSpace.lg,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                                decoration: BoxDecoration(
                                  color: FPalette.scrim80,
                                  borderRadius: BorderRadius.circular(KRadius.chip),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 0; i < n.pages; i++)
                                      Container(
                                        width: i == _at ? 18 : 6,
                                        height: 6,
                                        margin: const EdgeInsets.symmetric(horizontal: 3),
                                        decoration: BoxDecoration(
                                          color: i == _at ? FPalette.white : fc.textFaint,
                                          borderRadius: BorderRadius.circular(3),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    noteTitle(context, n),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                  Text(
                    [if (n.pages > 1) s.swipePages(n.pages), if (!n.mine) s.noName].join(' · '),
                    style: FType.small.copyWith(color: fc.textSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
