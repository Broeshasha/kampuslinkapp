import 'package:flutter/foundation.dart';

import '../data/notif_v2/notif_push.dart' show isPushRoute;

/// A challenge link (job 6) that arrived before sign-in / onboarding was
/// done: opened as soon as the student reaches Home. Also filled from the
/// Play install referrer (a friend's link -> Play Store -> first launch).
final pendingLink = ValueNotifier<String?>(null);

final _challenge = RegExp(r'^/c/[A-Za-z0-9]{6}$');

bool isChallengeLink(String location) => _challenge.hasMatch(location);

final _buddy = RegExp(r'^/b/[A-Za-z0-9]{6}$');

/// A Study Buddy invitation (kampus-link.com/b/CODE).
bool isBuddyLink(String location) => _buddy.hasMatch(location);

/// Called with the link [takePendingLink] hands out (Notifications V2: the
/// router clears the tapped push's target saved in the prefs).
void Function(String link)? onPendingLinkTaken;

/// Takes (and clears) the waiting link: a challenge link, or the screen of
/// a tapped push (Notifications V2) that came before sign-in / onboarding.
String? takePendingLink() {
  final v = pendingLink.value;
  pendingLink.value = null;
  final ok = v != null && (isChallengeLink(v) || isBuddyLink(v) || isPushRoute(v));
  if (ok) onPendingLinkTaken?.call(v);
  return ok ? v : null;
}

/// Play install referrer "challenge=ABCD23" -> "/c/ABCD23", "buddy=ABCD23"
/// -> "/b/ABCD23" (null = none).
String? linkFromReferrer(String? referrer) {
  final m = RegExp(r'(?:^|&)(challenge|buddy)=([A-Za-z0-9]{6})(?:&|$)').firstMatch(referrer ?? '');
  return m == null ? null : '/${m.group(1) == 'buddy' ? 'b' : 'c'}/${m.group(2)!.toUpperCase()}';
}
