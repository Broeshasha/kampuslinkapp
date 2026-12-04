import 'package:flutter/foundation.dart';

/// A challenge link (job 6) that arrived before sign-in / onboarding was
/// done: opened as soon as the student reaches Home. Also filled from the
/// Play install referrer (a friend's link -> Play Store -> first launch).
final pendingLink = ValueNotifier<String?>(null);

final _challenge = RegExp(r'^/c/[A-Za-z0-9]{6}$');

bool isChallengeLink(String location) => _challenge.hasMatch(location);

/// Takes (and clears) the waiting link.
String? takePendingLink() {
  final v = pendingLink.value;
  pendingLink.value = null;
  return v != null && isChallengeLink(v) ? v : null;
}

/// Play install referrer "challenge=ABCD23" -> "/c/ABCD23" (null = none).
String? linkFromReferrer(String? referrer) {
  final m = RegExp(r'(?:^|&)challenge=([A-Za-z0-9]{6})(?:&|$)')
      .firstMatch(referrer ?? '');
  return m == null ? null : '/c/${m.group(1)!.toUpperCase()}';
}
