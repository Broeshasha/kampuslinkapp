import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The camera of the social screens: the BACK camera, no sound, nothing
/// else. (test/social/photo_rules_test.dart fails when another lens is used.)
abstract class PhotoCamera {
  /// false = no permission or no back camera.
  Future<bool> open();
  Widget preview();

  /// The path of the photo in the app's cache.
  Future<String> shoot();
  Future<void> close();
}

class _BackCamera implements PhotoCamera {
  CameraController? _c;

  @override
  Future<bool> open() async {
    try {
      final back = (await availableCameras()).where((c) => c.lensDirection == CameraLensDirection.back).firstOrNull;
      if (back == null) return false;
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      _c = c;
      await c.initialize();
      try {
        await c.setFlashMode(FlashMode.off);
      } on CameraException {
        // a phone without a flash
      }
      return true;
    } on CameraException {
      await close();
      return false;
    }
  }

  @override
  Widget preview() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    final size = c.value.previewSize;
    // fills the frame (cropped, never stretched)
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(width: size?.height ?? 3, height: size?.width ?? 4, child: CameraPreview(c)),
      ),
    );
  }

  @override
  Future<String> shoot() async => (await _c!.takePicture()).path;

  @override
  Future<void> close() async {
    final c = _c;
    _c = null;
    await c?.dispose();
  }
}

/// Replaced in tests.
final photoCameraProvider = Provider<PhotoCamera Function()>((_) => _BackCamera.new);
