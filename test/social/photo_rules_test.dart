// The photo rules of the social features (docs/claude/HANDOVER_SOCIAL.md):
// they must not change by accident.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final files = {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart')) f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
  };
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('one file only may open the gallery, and only the note camera uses it', () {
    bool picks(String s) => RegExp("import 'package:(image_picker|file_picker|photo_manager|wechat|images_picker)").hasMatch(s);
    expect([for (final f in files.entries) if (picks(f.value)) f.key], ['lib/features/social/note_gallery.dart']);
    expect(
      [for (final f in files.entries) if (f.value.contains('note_gallery.dart')) f.key],
      ['lib/features/social/note_camera_page.dart'],
    );
  });

  test('the Study Desk never touches a gallery', () {
    for (final f in files.entries.where((f) => f.key.contains('desk'))) {
      expect(f.value.toLowerCase(), isNot(contains('gallery')), reason: f.key);
      expect(f.value, isNot(contains('image_picker')), reason: f.key);
    }
  });

  test('back camera only, no sound, in one file', () {
    final users = [for (final f in files.entries) if (f.value.contains('package:camera/')) f.key];
    expect(users, ['lib/features/social/photo_camera.dart']);
    final cam = files[users.single]!;
    expect(cam, contains('CameraLensDirection.back'));
    expect(cam, contains('enableAudio: false'));
    for (final f in files.entries) {
      expect(f.value, isNot(contains('CameraLensDirection.front')), reason: f.key);
      expect(f.value, isNot(contains('CameraDevice.front')), reason: f.key);
      expect(f.value, isNot(contains('ImageSource.camera')), reason: f.key);
    }
  });

  test('no microphone and no storage permission; a camera is not required', () {
    for (final p in ['RECORD_AUDIO', 'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE']) {
      expect(manifest, matches(RegExp('android.permission.$p" tools:node="remove"')), reason: p);
    }
    expect(manifest, isNot(contains('READ_MEDIA_IMAGES')));
    expect(manifest, matches(RegExp('android.hardware.camera" android:required="false"')));
  });

  test('no photo model on the phone: the server checks (founder, 25 Dec 2026)', () {
    final all = [File('pubspec.yaml').readAsStringSync(), File('pubspec.lock').readAsStringSync(), ...files.values].join('\n');
    for (final p in ['mlkit', 'nsfw_detector', 'tflite', 'litert']) {
      expect(all.toLowerCase(), isNot(contains(p)), reason: p);
    }
  });

  test('photos go to kl-media only, never to a public address', () {
    for (final f in files.entries.where((f) => f.key.contains('/social/'))) {
      expect(f.value, isNot(contains('files.kampus-link.com')), reason: f.key);
      expect(f.value, isNot(contains('getPublicUrl')), reason: f.key);
      expect(f.value, isNot(contains('Image.network')), reason: f.key);
    }
  });
}
