import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/media_client.dart';
import '../../data/social/notes.dart';
import '../../data/social/social_api.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/haptics.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'buddy_sheets.dart' show showSocialSheet;
import 'buddy_widgets.dart' show BigButton;

/// The yellow folder (founder's design), with a lock when it holds private
/// notes.
class FolderIcon extends StatelessWidget {
  const FolderIcon({super.key, this.width = 88, this.locked = false});

  final double width;
  final bool locked;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: width,
      height: width * 52 / 64,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: CustomPaint(painter: const _FolderPainter())),
          if (locked)
            PositionedDirectional(
              end: -2,
              bottom: -4,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: context.fc.text,
                child: Icon(Icons.lock_rounded, size: 14, color: context.fc.surface),
              ),
            ),
        ],
      ),
    ),
  );
}

class _FolderPainter extends CustomPainter {
  const _FolderPainter();

  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 64, s.height / 52);
    Paint p(Color x) => Paint()..color = x;
    final back = Path()
      ..moveTo(4, 8)
      ..arcToPoint(const Offset(8, 4), radius: const Radius.circular(4))
      ..lineTo(21.5, 4)
      ..lineTo(26.5, 9)
      ..lineTo(56, 9)
      ..arcToPoint(const Offset(60, 13), radius: const Radius.circular(4))
      ..lineTo(60, 44)
      ..arcToPoint(const Offset(56, 48), radius: const Radius.circular(4))
      ..lineTo(8, 48)
      ..arcToPoint(const Offset(4, 44), radius: const Radius.circular(4))
      ..close();
    c.drawPath(back, p(FPalette.folderBack));
    void paper(Rect r, double turn, Color color) {
      c.save();
      c.translate(r.center.dx, r.center.dy);
      c.rotate(turn);
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: r.width, height: r.height), const Radius.circular(1.5)),
        p(color),
      );
      c.restore();
    }

    paper(const Rect.fromLTWH(12, 10, 36, 26), -0.07, FPalette.white);
    paper(const Rect.fromLTWH(16, 8, 34, 26), 0.087, FPalette.folderPaper);
    final front = RRect.fromRectAndRadius(const Rect.fromLTWH(2, 16, 60, 32), const Radius.circular(4));
    c.drawRRect(front, p(FPalette.folderFront));
    c.save();
    c.clipRRect(front);
    c.drawRect(const Rect.fromLTWH(2, 16, 60, 6), p(FPalette.folderEdge));
    c.restore();
  }

  @override
  bool shouldRepaint(_FolderPainter old) => false;
}

/// One folder with its name and count.
class FolderTile extends StatelessWidget {
  const FolderTile({super.key, required this.folder, required this.onTap, this.sub, this.iconWidth = 88, this.locks = true});

  final NoteFolder folder;
  final VoidCallback onTap;
  final String? sub;
  final double iconWidth;

  /// false = every note is private: a lock says nothing.
  final bool locks;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final n = NotesStrings.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(KRadius.chip),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.sm, horizontal: KSpace.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FolderIcon(width: iconWidth, locked: locks && folder.private > 0),
            const SizedBox(height: KSpace.xs),
            Text(
              FhemtStrings.of(context).subjectName(folder.subject),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: FType.label.copyWith(color: fc.text),
            ),
            Text(sub ?? n.notes(folder.count), textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
          ],
        ),
      ),
    );
  }
}

/// A row of 3 folders per line that never overflows with big text.
class FolderGrid extends StatelessWidget {
  const FolderGrid({super.key, required this.folders, required this.onOpen, this.subOf, this.iconWidth = 88, this.locks = true});

  final List<NoteFolder> folders;
  final void Function(NoteFolder) onOpen;
  final String Function(NoteFolder)? subOf;
  final double iconWidth;
  final bool locks;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < folders.length; i += 3)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var k = i; k < i + 3; k++)
              Expanded(
                child: k < folders.length
                    ? FolderTile(
                        key: ValueKey('folder-${folders[k].subject.name}'),
                        folder: folders[k],
                        sub: subOf?.call(folders[k]),
                        iconWidth: iconWidth,
                        locks: locks,
                        onTap: () => onOpen(folders[k]),
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );
}

/// One photo from kl-media (cache first). Full photos of a note are asked 3
/// at a time: fewer requests.
class NotePhoto extends ConsumerWidget {
  const NotePhoto({super.key, required this.photo, this.pages = 1, this.fit = BoxFit.cover, this.label});

  final PhotoRef photo;
  final int pages;
  final BoxFit fit;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    if (!photo.thumb && pages > 1) {
      final first = (photo.page - 1) ~/ 3 * 3 + 1;
      unawaited(
        ref.read(mediaClientProvider).loadMany([
          for (var p = first; p < first + 3 && p <= pages; p++) PhotoRef(photo.id, p, kind: photo.kind),
        ]),
      );
    }
    final v = ref.watch(photoProvider(photo));
    final bytes = v.value;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        semanticLabel: label,
        errorBuilder: (_, _, _) => ColoredBox(color: fc.surfaceSunken),
      );
    }
    return ColoredBox(
      color: fc.surfaceSunken,
      child: Center(
        child: v.isLoading
            ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: fc.textFaint))
            : IconButton(
                tooltip: NotesStrings.of(context).retry,
                onPressed: () => ref.invalidate(photoProvider(photo)),
                icon: Icon(Icons.refresh_rounded, color: fc.textSoft),
              ),
      ),
    );
  }
}

(IconData, Color, String) reactionLook(BuildContext context, Reaction r) {
  final fc = context.fc;
  final s = NotesStrings.of(context);
  return switch (r) {
    Reaction.heart => (Icons.favorite_rounded, fc.live, s.heart),
    Reaction.fire => (Icons.local_fire_department_rounded, fc.flame, s.fire),
    Reaction.courage => (Icons.emoji_food_beverage_rounded, fc.success, s.courage),
  };
}

void showNoteError(BuildContext context, SocialAnswer a) {
  if (!a.ok) showNoteLine(context, NotesStrings.of(context).error(a.error!));
}

void showNoteLine(BuildContext context, String text) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// The 3 reactions on the side of a photo (white on the picture).
class ReactionColumn extends ConsumerWidget {
  const ReactionColumn({super.key, required this.note, required this.onChanged});

  final Note note;
  final void Function(Reaction?) onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final r in Reaction.values)
        Builder(
          builder: (context) {
            final (icon, color, label) = reactionLook(context, r);
            final on = note.my == r;
            return Semantics(
              button: true,
              selected: on,
              label: '$label ${note.counts[r] ?? 0}',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey('react-${r.name}'),
                borderRadius: BorderRadius.circular(KRadius.card),
                onTap: note.mine
                    ? null
                    : () {
                        unawaited(Haptics.selection());
                        onChanged(on ? null : r);
                      },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: KSpace.xs, horizontal: KSpace.xs),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: on ? FPalette.white : FPalette.scrim80,
                        child: Icon(icon, size: 26, color: on ? color : FPalette.white),
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
                        child: Text('${note.counts[r] ?? 0}', style: FType.label.copyWith(color: FPalette.white)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
}

const reportReasons = ['face', 'name', 'school', 'insult', 'shocking', 'other'];

/// «Signaler / Bloquer». true = the note must leave the screen.
Future<bool> showReportOrBlock(BuildContext context, WidgetRef ref, {Note? note, String? deskId, required String nickname}) async {
  final s = NotesStrings.of(context);
  final fc = context.fc;
  final act = await showSocialSheet<String>(
    context,
    Builder(
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (note != null || deskId != null)
            ListTile(
              key: const ValueKey('note-report'),
              leading: Icon(Icons.flag_outlined, color: fc.danger),
              title: Text(deskId == null ? s.report : s.reportDesk, style: FType.bodyStrong.copyWith(color: fc.danger)),
              onTap: () => Navigator.pop(sheet, 'report'),
            ),
          ListTile(
            key: const ValueKey('student-report'),
            leading: Icon(Icons.person_off_outlined, color: fc.danger),
            title: Text(s.reportStudent(nickname), style: FType.bodyStrong.copyWith(color: fc.danger)),
            onTap: () => Navigator.pop(sheet, 'student'),
          ),
          ListTile(
            key: const ValueKey('note-block'),
            leading: Icon(Icons.block_rounded, color: fc.text),
            title: Text(s.block(nickname), style: FType.bodyStrong.copyWith(color: fc.text)),
            onTap: () => Navigator.pop(sheet, 'block'),
          ),
        ],
      ),
    ),
  );
  if (act == null || !context.mounted) return false;
  if (act == 'block') {
    final yes = await askYes(context, s.blockAsk(nickname), s.block(nickname));
    if (!yes) return false;
    final a = await ref.read(noteActionsProvider).block(nickname);
    if (a.ok) unawaited(Analytics.log('social_block'));
    if (context.mounted) showNoteError(context, a);
    return a.ok;
  }
  final reason = await showSocialSheet<String>(
    context,
    Builder(
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.whatProblem, style: FType.title.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          for (final r in reportReasons)
            if (act != 'student' || r != 'face')
            ListTile(
              key: ValueKey('reason-$r'),
              title: Text(s.reason(r), style: FType.body.copyWith(color: fc.text)),
              onTap: () => Navigator.pop(sheet, r),
            ),
        ],
      ),
    ),
  );
  if (reason == null || !context.mounted) return false;
  if (act == 'student') {
    final a = await ref.read(noteActionsProvider).reportStudent(nickname, reason);
    if (a.ok) unawaited(Analytics.log('social_report'));
    if (context.mounted) a.ok ? showNoteLine(context, s.reported) : showNoteError(context, a);
    return false; // nothing leaves the screen; «Bloquer» does that
  }
  final a = await ref.read(noteActionsProvider).report(deskId == null ? 'note' : 'desk', deskId ?? note!.id, reason);
  if (a.ok) unawaited(Analytics.log('social_report'));
  if (context.mounted) a.ok ? showNoteLine(context, s.reported) : showNoteError(context, a);
  return a.ok;
}

/// One clear question in a sheet: a big button and «Annuler».
Future<bool> askYes(BuildContext context, String question, String yes, {String? no}) async =>
    await showSocialSheet<bool>(
      context,
      Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(question, textAlign: TextAlign.center, style: FType.title.copyWith(color: sheet.fc.text)),
            const SizedBox(height: KSpace.lg),
            BigButton(key: const ValueKey('ask-yes'), label: yes, onTap: () => Navigator.pop(sheet, true)),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => Navigator.pop(sheet, false),
              child: Text(no ?? NotesStrings.of(sheet).cancel),
            ),
          ],
        ),
      ),
    ) ??
    false;

/// «Suivre» (small, outlined). Shows nothing when following is not possible.
class FollowButton extends ConsumerWidget {
  const FollowButton({super.key, required this.nickname, required this.following});

  final String nickname;
  final bool following;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(followOnProvider)) return const SizedBox.shrink();
    final s = NotesStrings.of(context);
    return OutlinedButton(
      key: ValueKey('follow-$nickname'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 40), visualDensity: VisualDensity.compact),
      onPressed: () async {
        unawaited(Haptics.selection());
        if (!following) unawaited(Analytics.log('social_follow'));
        final a = await ref.read(noteActionsProvider).follow(nickname, !following);
        if (context.mounted) showNoteError(context, a);
      },
      child: Text(following ? s.followed : s.follow),
    );
  }
}
