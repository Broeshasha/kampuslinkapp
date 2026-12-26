import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'photo_camera.dart';

/// What the note camera and the desk camera share.

/// Opens the camera with the page and gives it back to the phone when the app
/// is not in front.
mixin CameraLife<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final PhotoCamera camera = ref.read(photoCameraProvider)();

  /// null = opening, false = no camera / no permission.
  bool? cameraReady;
  bool shooting = false;
  int _turn = 0;
  late final _watch = _Life(_changed);

  void startCamera() {
    WidgetsBinding.instance.addObserver(_watch);
    unawaited(_open());
  }

  void stopCamera() {
    WidgetsBinding.instance.removeObserver(_watch);
    _turn++;
    unawaited(camera.close());
  }

  Future<void> _open() async {
    final turn = ++_turn;
    final ok = !kIsWeb && await camera.open().catchError((Object _) => false);
    if (!mounted || turn != _turn) return;
    setState(() => cameraReady = ok);
  }

  void _changed(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) {
      _turn++;
      if (mounted) setState(() => cameraReady = null);
      unawaited(camera.close());
    } else if (s == AppLifecycleState.resumed && cameraReady != true) {
      // back from the settings with the permission, or from another app
      unawaited(_open());
    }
  }
}

class _Life with WidgetsBindingObserver {
  _Life(this.onChange);
  final void Function(AppLifecycleState) onChange;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onChange(state);
}

/// The picture of the camera with the rule on top.
class CameraBox extends StatelessWidget {
  const CameraBox({super.key, required this.camera, required this.ready, required this.hint});

  final PhotoCamera camera;
  final bool? ready;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return ClipRRect(
      borderRadius: BorderRadius.circular(KRadius.card),
      child: ColoredBox(
        color: fc.surfaceSunken,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready == true) camera.preview(),
            if (ready == false)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.xl),
                  child: Text(
                    NotesStrings.of(context).noCamera,
                    textAlign: TextAlign.center,
                    style: FType.body.copyWith(color: fc.textSoft),
                  ),
                ),
              ),
            if (ready == null) const Center(child: CircularProgressIndicator()),
            PositionedDirectional(top: KSpace.md, start: KSpace.md, end: KSpace.md, child: RuleLine(hint)),
          ],
        ),
      ),
    );
  }
}

/// «Pas de visage, pas de nom.» on a dark band.
class RuleLine extends StatelessWidget {
  const RuleLine(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
    decoration: BoxDecoration(color: FPalette.scrim80, borderRadius: BorderRadius.circular(KRadius.chip)),
    child: Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 18, color: context.fc.spark),
        const SizedBox(width: KSpace.sm),
        Expanded(
          child: Text(text, style: FType.small.copyWith(color: FPalette.white, fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );
}

class Shutter extends StatelessWidget {
  const Shutter({super.key, required this.on, required this.busy, required this.onTap});

  final bool on, busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Semantics(
      button: true,
      enabled: on,
      label: NotesStrings.of(context).shoot,
      child: GestureDetector(
        key: const ValueKey('camera-shutter'),
        onTap: on ? onTap : null,
        child: Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? fc.spark : fc.surfaceRaised,
            border: Border.all(color: on ? FPalette.white : fc.hairline, width: 5),
          ),
          child: busy ? const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(strokeWidth: 3)) : null,
        ),
      ),
    );
  }
}

/// The top of both cameras: close, and «Bureau 24 h | Note» when both are on.
class CameraTop extends StatelessWidget {
  const CameraTop({super.key, required this.onClose, required this.desk, this.onSwitch});

  final VoidCallback onClose;
  final bool desk;

  /// null = only one of the two is on.
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NotesStrings.of(context);
    Widget side(String text, bool on) => Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? fc.brand : FPalette.clear,
        borderRadius: BorderRadius.circular(KRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(on ? 'mode-on' : 'mode-other'),
          onTap: on ? null : onSwitch,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FType.label.copyWith(color: on ? FPalette.white : fc.textSoft),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('camera-close'),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: fc.text),
          ),
          Expanded(
            child: onSwitch == null
                ? Text(
                    desk ? s.myDesk : s.newNote,
                    textAlign: TextAlign.center,
                    style: FType.title.copyWith(color: fc.text),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [Flexible(child: side(s.deskMode, desk)), Flexible(child: side(s.note, !desk))],
                  ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}
