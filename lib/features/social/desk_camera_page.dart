import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/social/desk.dart';
import '../../data/social/notes.dart' show myNicknameProvider, noteSubjectsProvider, notesOnProvider;
import '../../data/social/photo_prep.dart';
import '../../data/social/social_api.dart' show PhotoCheck;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'buddy_widgets.dart' show BigButton;
import 'camera_parts.dart';
import 'notes_widgets.dart' show showNoteLine;

/// «Mon bureau»: a photo taken now with the back camera. No other way in:
/// test/social/photo_rules_test.dart keeps it so.
class DeskCameraPage extends ConsumerStatefulWidget {
  const DeskCameraPage({super.key});

  @override
  ConsumerState<DeskCameraPage> createState() => _DeskCameraPageState();
}

class _DeskCameraPageState extends ConsumerState<DeskCameraPage> with CameraLife {
  FSubject? _subject;
  PreparedPhoto? _photo;
  String _id = '';
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    startCamera();
  }

  @override
  void dispose() {
    stopCamera();
    super.dispose();
  }

  Future<void> _shoot() async {
    if (shooting) return;
    setState(() => shooting = true);
    final s = NotesStrings.of(context);
    final prep = ref.read(photoPrepProvider);
    try {
      final path = await camera.shoot();
      try {
        final p = await prep.prepare(path);
        if (!mounted) return;
        setState(() {
          _photo = p;
          _id = newDeskId();
        });
      } finally {
        await prep.tools.remove(path);
      }
    } on PhotoRefused catch (e) {
      unawaited(Analytics.log('note_refused', {'why': e.why}));
      if (mounted) showNoteLine(context, s.refused(e.why));
    } catch (_) {
      if (mounted) showNoteLine(context, s.refused('broken'));
    } finally {
      if (mounted) setState(() => shooting = false);
    }
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final s = NotesStrings.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final a = await ref.read(deskProvider.notifier).post(_id, _photo!, _subject);
    if (a.check == 'blocked') {
      unawaited(Analytics.log('note_refused', {'why': 'server'}));
      if (!mounted) return;
      setState(() {
        _sending = false;
        _photo = null; // back to the camera
      });
      showNoteLine(context, s.deskBlocked);
      return;
    }
    if (a.ok) {
      unawaited(Analytics.log('desk_posted'));
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(a.check == 'pending' ? s.deskChecking : s.deskSent)));
      if (mounted) _close();
      return;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    showNoteLine(context, switch (a.error) {
      'daily_limit' => s.deskLimit,
      'new_account' => s.deskNew,
      final e => s.error(e!),
    });
  }

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  @override
  Widget build(BuildContext context) => Theme(
    data: FhemtTheme.dark(),
    child: Builder(
      builder: (context) => PopScope(
        canPop: !_sending,
        child: FhemtFrame(
          phone: true,
          child: Scaffold(body: SafeArea(child: _photo == null ? _camera(context) : _check(context, _photo!))),
        ),
      ),
    ),
  );

  Widget _camera(BuildContext context) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    return Column(
      children: [
        CameraTop(
          desk: true,
          onClose: _close,
          onSwitch: ref.watch(notesOnProvider) ? () => context.pushReplacement('/notes/new') : null,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KSpace.md, KSpace.xs, KSpace.md, KSpace.sm),
            child: CameraBox(camera: camera, ready: cameraReady, hint: shooting ? s.preparing : s.frameDesk),
          ),
        ),
        _subjects(context),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
          child: Text(
            s.desk24,
            textAlign: TextAlign.center,
            style: FType.label.copyWith(color: fc.text),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(KSpace.sm),
          child: Shutter(on: cameraReady == true && !shooting, busy: shooting, onTap: _shoot),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
          child: Text(s.deskFooter, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textFaint)),
        ),
      ],
    );
  }

  /// Optional: nothing is chosen, a second tap takes it back.
  Widget _subjects(BuildContext context) => SizedBox(
    height: 56,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xs),
      children: [
        for (final x in ref.watch(noteSubjectsProvider))
          if (x != FSubject.general)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: KSpace.sm),
              child: ChoiceChip(
                key: ValueKey('subject-${x.name}'),
                label: Text(FhemtStrings.of(context).subjectName(x)),
                selected: _subject == x,
                showCheckmark: false,
                onSelected: _sending ? null : (on) => setState(() => _subject = on ? x : null),
              ),
            ),
      ],
    ),
  );

  Widget _check(BuildContext context, PreparedPhoto p) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    final nickname = ref.watch(myNicknameProvider);
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(KRadius.card),
              child: Image.memory(p.full, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            ),
          ),
        ),
        _subjects(context),
        // a small phone with big letters: the text scrolls, the buttons stay
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.25),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: Text(
              s.deskCheck(nickname),
              style: FType.small.copyWith(color: fc.text),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Column(
            children: [
              BigButton(key: const ValueKey('desk-publish'), label: s.publish, busy: _sending, onTap: _send),
              TextButton(
                key: const ValueKey('desk-again'),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _sending ? null : () => setState(() => _photo = null),
                child: Text(s.again),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
