import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// NOTES ONLY: Android's own photo picker (the app gets the chosen pictures
/// and nothing else, so no storage permission). The Study Desk never offers
/// it: test/social/photo_rules_test.dart fails when another file imports this
/// package.
typedef PickNotePhotos = Future<List<String>> Function(int max);

Future<List<String>> _pick(int max) async {
  if (max <= 0) return const [];
  final android = ImagePickerPlatform.instance;
  if (android is ImagePickerAndroid) android.useAndroidPhotoPicker = true;
  final picker = ImagePicker();
  // the plugin refuses a limit of 1
  final got = max == 1
      ? [?await picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false)]
      : await picker.pickMultiImage(limit: max, requestFullMetadata: false);
  return [for (final f in got.take(max)) f.path];
}

final noteGalleryProvider = Provider<PickNotePhotos>((_) => _pick);
