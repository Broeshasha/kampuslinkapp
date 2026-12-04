import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:play_install_referrer/play_install_referrer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/logging/logger.dart';
import 'pending_link.dart';

const _checkedKey = 'install_referrer_checked';

/// Job 6: a friend's challenge link -> Google Play -> first launch: the Play
/// install referrer carries "challenge=CODE"; the app opens that challenge
/// after the username (pendingLink). Read once per install, Android only.
Future<void> readInstallReferrer(SharedPreferences prefs) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  if (prefs.getBool(_checkedKey) ?? false) return;
  try {
    final r = await PlayInstallReferrer.installReferrer;
    await prefs.setBool(_checkedKey, true);
    final link = linkFromReferrer(r.installReferrer);
    if (link != null) pendingLink.value = link;
  } catch (error) {
    // no Play Store (emulator, sideload): nothing to open
    appLog.warn('install referrer: $error');
    await prefs.setBool(_checkedKey, true);
  }
}
