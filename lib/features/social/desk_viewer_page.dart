import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/buddy.dart' show socialNowProvider;
import '../../data/social/desk.dart';
import '../../data/social/media_client.dart';
import '../../data/social/notes.dart' show Reaction, noteActionsProvider, notesPublicProvider;
import '../../ui/fhemt/buddy_strings.dart' show BuddyStrings;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/haptics.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import '../profile/profile_page.dart' show avatarFor, shownAvatarProvider;
import 'notes_widgets.dart';

/// The desks, one photo after the other. [nickname] null = mine (numbers of
/// reactions and «Supprimer»). Tap the side = next / before, hold = pause.
class DeskViewerPage extends ConsumerStatefulWidget {
  const DeskViewerPage({super.key, this.nickname});

  final String? nickname;

  @override
  ConsumerState<DeskViewerPage> createState() => _DeskViewerPageState();
}

class _DeskViewerPageState extends ConsumerState<DeskViewerPage> with SingleTickerProviderStateMixin {
  late final _bar = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(1);
    });

  /// The order at the moment of opening: it must not jump while looking.
  late final List<String> _people = [
    for (final s in ref.read(deskProvider)?.stories ?? const <DeskStory>[]) s.nickname,
  ];
  late String? _who = widget.nickname;
  String? _snapId;
  String? _started;

  bool get _mine => widget.nickname == null;

  @override
  void initState() {
    super.initState();
    unawaited(Analytics.log('desk_opened'));
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  List<DeskSnap> _snapsOf(DeskState? d, String? who) => who == null
      ? (d?.mine ?? const [])
      : (d?.stories.where((s) => s.nickname == who).firstOrNull?.snaps ?? const []);

  void _close() {
    if (mounted) context.canPop() ? context.pop() : context.go('/home');
  }

  void _go(int step) {
    if (!mounted) return;
    final d = ref.read(deskProvider);
    final snaps = _snapsOf(d, _who);
    final i = snaps.indexWhere((s) => s.id == _snapId) + step;
    if (i >= 0 && i < snaps.length) return setState(() => _snapId = snaps[i].id);
    if (!_mine) {
      for (var p = _people.indexOf(_who!) + step; p >= 0 && p < _people.length; p += step) {
        final next = _snapsOf(d, _people[p]);
        if (next.isEmpty) continue;
        return setState(() {
          _who = _people[p];
          _snapId = null;
        });
      }
    }
    if (step > 0) {
      _close();
    } else {
      _bar.forward(from: 0);
    }
  }

  /// The time runs only once the photo is on the screen.
  void _show(DeskSnap snap, bool loaded) {
    if (_started == snap.id || !loaded) return;
    _started = snap.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_mine) ref.read(deskProvider.notifier).sawIt(snap.id);
      // phone set to «no animations»: the student goes on with a tap
      if (!MediaQuery.disableAnimationsOf(context)) _bar.forward(from: 0);
    });
  }

  Future<void> _paused(Future<void> Function() f) async {
    _bar.stop();
    await f();
    if (mounted && !_bar.isCompleted && !MediaQuery.disableAnimationsOf(context)) unawaited(_bar.forward());
  }

  Future<void> _menu(DeskSnap snap) => _paused(() async {
    if (_mine) {
      final s = NotesStrings.of(context);
      if (!await askYes(context, s.deleteDesk, s.delete) || !mounted) return;
      final a = await ref.read(deskProvider.notifier).delete(snap.id);
      if (mounted) showNoteError(context, a);
      return;
    }
    final who = _who!;
    final gone = await showReportOrBlock(context, ref, deskId: snap.id, nickname: who);
    if (!gone || !mounted) return;
    // blocked = the whole student leaves, reported = this photo
    final blocked = ref.read(noteActionsProvider).lastBlocked == who;
    _go(1);
    ref.read(deskProvider.notifier).drop(id: snap.id, nickname: blocked ? who : null);
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: FhemtTheme.dark(),
    child: Builder(
      builder: (context) {
        final d = ref.watch(deskProvider);
        final snaps = _snapsOf(d, _who);
        if (snaps.isEmpty) {
          // opened from an alert before the list is here, or all gone
          return FhemtFrame(
            phone: true,
            child: Scaffold(
              appBar: AppBar(),
              body: Center(child: d == null ? const CircularProgressIndicator() : Text(NotesStrings.of(context).notFound)),
            ),
          );
        }
        var i = snaps.indexWhere((s) => s.id == _snapId);
        if (i < 0) {
          i = _mine ? 0 : snaps.indexWhere((s) => !d!.seen.contains(s.id));
          if (i < 0) i = 0;
          _snapId = snaps[i].id;
        }
        final snap = snaps[i];
        _show(snap, ref.watch(photoProvider(snap.photo)).value != null);
        return FhemtFrame(phone: true, child: Scaffold(body: SafeArea(child: _body(context, snaps, i, snap))));
      },
    ),
  );

  Widget _body(BuildContext context, List<DeskSnap> snaps, int i, DeskSnap snap) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final who = _who;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.sm, KSpace.md, 0),
          child: Row(
            children: [
              for (var k = 0; k < snaps.length; k++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: k == i
                          ? AnimatedBuilder(
                              animation: _bar,
                              builder: (_, _) => LinearProgressIndicator(
                                value: _started == snap.id ? (_bar.value == 0 ? 0.02 : _bar.value) : 0,
                                minHeight: 4,
                                color: FPalette.white,
                                backgroundColor: fc.hairline,
                              ),
                            )
                          : LinearProgressIndicator(
                              value: k < i ? 1 : 0,
                              minHeight: 4,
                              color: FPalette.white,
                              backgroundColor: fc.hairline,
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(KSpace.md, KSpace.sm, 0, KSpace.sm),
          child: Row(
            children: [
              FhemtAvatar(id: who == null ? ref.watch(shownAvatarProvider) : avatarFor(who), size: 40),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: InkWell(
                  key: const ValueKey('desk-author'),
                  onTap: who == null || !ref.watch(notesPublicProvider)
                      ? null
                      : () => _paused(() async => context.push('/u/${Uri.encodeComponent(who)}')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        who == null ? s.myDesk : BuddyStrings.nick(who),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                      Text(
                        s.deskTime(snap.at, snap.expires, ref.read(socialNowProvider)()),
                        maxLines: 2,
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('desk-more'),
                tooltip: _mine ? s.delete : s.more,
                onPressed: () => unawaited(_menu(snap)),
                icon: Icon(_mine ? Icons.delete_outline_rounded : Icons.more_horiz_rounded, color: fc.text),
              ),
              IconButton(
                key: const ValueKey('desk-close'),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: _close,
                icon: Icon(Icons.close_rounded, color: fc.text),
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
                  NotePhoto(photo: snap.photo, label: s.myDesk),
                  Row(
                    children: [
                      for (final step in const [-1, 1])
                        Expanded(
                          flex: step == 1 ? 2 : 1,
                          child: GestureDetector(
                            key: ValueKey(step == 1 ? 'desk-next' : 'desk-before'),
                            behavior: HitTestBehavior.translucent,
                            onTap: () => _go(step),
                            onLongPressStart: (_) => _bar.stop(),
                            onLongPressEnd: (_) {
                              if (!MediaQuery.disableAnimationsOf(context)) unawaited(_bar.forward());
                            },
                          ),
                        ),
                    ],
                  ),
                  if (snap.subject != null || snap.hidden)
                    PositionedDirectional(
                      start: KSpace.md,
                      end: KSpace.md,
                      bottom: KSpace.md,
                      child: IgnorePointer(
                        child: Align(
                          alignment: AlignmentDirectional.bottomStart,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.xs),
                            decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
                            child: Text(
                              snap.hidden ? s.hiddenLine : s.studying(FhemtStrings.of(context).subjectName(snap.subject!)),
                              style: FType.label.copyWith(color: FPalette.white),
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
          padding: const EdgeInsets.all(KSpace.md),
          child: Column(
            children: [
              if (who != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.sm),
                  child: Text(s.deskReact(who), textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
                ),
              Row(
                children: [
                  for (final r in Reaction.values) ...[
                    if (r != Reaction.values.first) const SizedBox(width: KSpace.sm),
                    Expanded(child: _reaction(context, snap, r)),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _reaction(BuildContext context, DeskSnap snap, Reaction r) {
    final fc = context.fc;
    final (icon, color, label) = reactionLook(context, r);
    final on = !_mine && snap.my == r;
    return Semantics(
      button: !_mine,
      selected: on,
      child: Material(
        color: on ? fc.tint(color, 0.3) : fc.surface,
        borderRadius: BorderRadius.circular(KRadius.chip),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('desk-react-${r.name}'),
          onTap: _mine
              ? null
              : () async {
                  unawaited(Haptics.selection());
                  if (!on) unawaited(Analytics.log('desk_reaction', {'r': r.name}));
                  final a = await ref.read(deskProvider.notifier).react(snap, on ? null : r);
                  if (context.mounted) showNoteError(context, a);
                },
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(vertical: KSpace.xs, horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 24, color: color),
                Text(
                  _mine ? '${snap.counts[r] ?? 0}' : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FType.label.copyWith(color: fc.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
