import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import 'phase2_flags.dart' show flagOn;

/// The founder's account (sha256 fingerprint of the user id, the same value
/// as in backend/sql/117_ROLLBACK_P2_SWITCHES_ON_FOR_ALL.sql). Never a raw id.
const founderFingerprints = [
  'sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7',
  // the founder's Google account (16 Dec; the same id SQL 155 makes notification admin)
  'sha256:6700f92ed4f9f4038b849db1b8dac043ddafa986cf99b7ea6bbac3d7718cde71',
];

/// Debug and test tools (e.g. "Download check"): debug builds, or the
/// founder's account in a release build. Students never see them.
bool showsFounderTools(String? userId, {bool debug = kDebugMode}) =>
    debug || flagOn(founderFingerprints, userId);

final founderToolsProvider = Provider<bool>(
  (ref) => showsFounderTools(ref.watch(authControllerProvider).userId),
);
