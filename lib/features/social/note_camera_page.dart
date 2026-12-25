import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/desk.dart' show deskOnProvider;
import '../../data/social/note_draft.dart';
import '../../data/social/notes.dart';
import '../../ui/fhemt/buddy_strings.dart' show BuddyStrings;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'camera_parts.dart';
import 'note_gallery.dart';
import 'notes_widgets.dart';

/// The camera, always dark. Study Note: subject + Public / Private, camera or
/// gallery, up to 10 pages, then «Vérifie ta note».
class NoteCameraPage extends ConsumerStatefulWidget {
  const NoteCameraPage({super.key});

  @override
  ConsumerState<NoteCameraPage> createState() => _NoteCameraPageState();
}

class _NoteCameraPageState extends ConsumerState<NoteCameraPage> with CameraLife {
  @override
  void initState() {
    super.initState();
    startCamera();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final d = ref.read(noteDraftProvider);
      if (d.public != false && !ref.read(notesPublicProvider)) ref.read(noteDraftProvider.notifier).onlyPrivate();
      if (d.subject == null) {
        ref.read(noteDraftProvider.notifier).setSubject(ref.read(noteSubjectsProvider).first);
      }
    });
  }

  @override
  void dispose() {
    stopCamera();
    super.dispose();
  }

  Future<void> _add(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    final refused = await ref.read(noteDraftProvider.notifier).add(paths);
    if (!mounted || refused.isEmpty) return;
    unawaited(Analytics.log('note_refused', {'why': refused.first}));
    showNoteLine(context, NotesStrings.of(context).refused(refused.first));
  }

  Future<void> _shoot() async {
    if (shooting) return;
    setState(() => shooting = true);
    try {
      await _add([await camera.shoot()]);
    } catch (_) {
      if (mounted) showNoteLine(context, NotesStrings.of(context).refused('broken'));
    } finally {
      if (mounted) setState(() => shooting = false);
    }
  }

  Future<void> _gallery() async {
    final left = maxNotePages - ref.read(noteDraftProvider).pages.length;
    try {
      await _add(await ref.read(noteGalleryProvider)(left));
    } catch (_) {
      if (mounted) showNoteLine(context, NotesStrings.of(context).refused('broken'));
    }
  }

  Future<void> _close() async {
    final s = NotesStrings.of(context);
    if (ref.read(noteDraftProvider).pages.isNotEmpty && !await askYes(context, s.leaveAsk, s.leave, no: s.stay)) return;
    if (!mounted) return;
    ref.read(noteDraftProvider.notifier).clear();
    context.canPop() ? context.pop() : context.go('/home');
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: FhemtTheme.dark(),
    child: Builder(
      builder: (context) {
        final d = ref.watch(noteDraftProvider);
        return PopScope(
          canPop: d.pages.isEmpty,
          onPopInvokedWithResult: (did, _) {
            if (!did) unawaited(_close());
          },
          child: FhemtFrame(phone: true, child: Scaffold(body: SafeArea(child: LayoutBuilder(builder: (context, c) => _body(context, d, c.maxHeight))))),
        );
      },
    ),
  );

  Widget _body(BuildContext context, NoteDraft d, double height) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final f = FhemtStrings.of(context);
    final canShoot = d.canShoot && cameraReady == true && !shooting;
    return Column(
      children: [
        CameraTop(
          desk: false,
          onClose: _close,
          onSwitch: ref.watch(deskOnProvider) && d.pages.isEmpty ? () => context.pushReplacement('/desk/new') : null,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.xs, KSpace.md, 0),
            child: CameraBox(camera: camera, ready: cameraReady, hint: d.busy ? s.preparing : s.frameNote),
          ),
        ),
        // a small phone with big letters: this part scrolls, the shutter never leaves the screen
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * 0.4),
          child: SingleChildScrollView(
            child: Column(
              children: [
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
                  children: [
                    for (final x in ref.watch(noteSubjectsProvider))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: KSpace.sm),
                        child: ChoiceChip(
                          key: ValueKey('subject-${x.name}'),
                          label: Text(f.subjectName(x)),
                          selected: d.subject == x,
                          showCheckmark: false,
                          onSelected: (_) => ref.read(noteDraftProvider.notifier).setSubject(x),
                        ),
                      ),
                  ],
                ),
              ),
              if (ref.watch(notesPublicProvider)) Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _choice(context, d, true, s.public, s.publicSub)),
                      const SizedBox(width: KSpace.sm),
                      Expanded(child: _choice(context, d, false, s.private, s.privateSub)),
                    ],
                  ),
                ),
              ),
              if (!ref.watch(notesPublicProvider))
                const OnlyMeLine()
              else if (d.public == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
                  child: Text(
                    s.choose,
                    key: const ValueKey('camera-choose'),
                    textAlign: TextAlign.center,
                    style: FType.label.copyWith(color: fc.warning),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.xl, vertical: KSpace.md),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                child: TextButton(
                  key: const ValueKey('camera-gallery'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(56, 56)),
                  onPressed: d.canShoot ? _gallery : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.photo_library_outlined),
                      Text(s.gallery, maxLines: 1, overflow: TextOverflow.ellipsis, style: FType.small),
                    ],
                  ),
                ),
              ),
              Expanded(child: Center(child: Shutter(on: canShoot, busy: d.busy || shooting, onTap: _shoot))),
              SizedBox(width: 72, child: d.pages.isEmpty ? null : _stack(context, d, s)),
            ],
          ),
        ),
        if (height > 580) // a very small phone keeps the room for the picture
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
          child: Text(s.noteFooter, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textFaint)),
        ),
      ],
    );
  }

  Widget _choice(BuildContext context, NoteDraft d, bool public, String title, String sub) {
    final fc = context.fc;
    final on = d.public == public;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? fc.tint(fc.brand, 0.24) : fc.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.chip),
          side: BorderSide(color: on ? fc.brandText : fc.surface, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(public ? 'choice-public' : 'choice-private'),
          onTap: () => ref.read(noteDraftProvider.notifier).setPublic(public),
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title, style: FType.bodyStrong.copyWith(color: fc.text)),
                  Text(sub, style: FType.small.copyWith(color: fc.textSoft)),
                ],
              ),
            ),
          ),
        ),
      );
  }

  Widget _stack(BuildContext context, NoteDraft d, NotesStrings s) {
    final fc = context.fc;
    return InkWell(
      key: const ValueKey('camera-next'),
      onTap: d.busy ? null : () => context.push('/notes/check'),
      borderRadius: BorderRadius.circular(KRadius.chip),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Badge(
            backgroundColor: fc.brand,
            textColor: FPalette.white,
            label: Text('${d.pages.length}/$maxNotePages', textDirection: TextDirection.ltr),
            child: Container(
              width: 56,
              height: 56,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(KRadius.chip),
                border: Border.all(color: FPalette.white, width: 2),
              ),
              child: Image.memory(d.pages.last.thumb, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, child: Text(s.next, maxLines: 1, style: FType.label.copyWith(color: fc.text))),
        ],
      ),
    );
  }
}

/// Public notes are closed: one quiet line instead of a choice.
class OnlyMeLine extends StatelessWidget {
  const OnlyMeLine({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('only-me'),
    padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.lock_outline_rounded, size: 18, color: context.fc.textSoft),
        const SizedBox(width: KSpace.xs),
        Flexible(child: Text(NotesStrings.of(context).onlyMe, style: FType.label.copyWith(color: context.fc.textSoft))),
      ],
    ),
  );
}

/// The first line of a note: «SVT · Ch. 3 · Les enzymes».
String noteTitle(BuildContext context, Note n) => [
  FhemtStrings.of(context).subjectName(n.subject),
  if (n.chapterNo != null) NotesStrings.of(context).chapterNo(n.chapterNo!),
  if (n.chapter != null) BuddyStrings.nick(n.chapter!),
].join(' · ');
