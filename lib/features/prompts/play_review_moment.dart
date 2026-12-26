import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show isSignedInProvider;
import '../../core/logging/logger.dart';
import '../../data/prompts/play_review.dart';

/// The result screen is shown and calm before anything is asked.
const reviewCalm = Duration(milliseconds: 1500);

/// A good result: 70 % or more.
bool goodScore(int right, int total) => total > 0 && right * 100 >= total * 70;

/// Right after a WIN, once its result screen is shown: a lesson quiz or a
/// Brain session with a good score, a streak milestone, a won Challenge.
/// Never from a button. Google may show its sheet or not; the app goes on.
Future<void> maybeAskReview(BuildContext context, WidgetRef ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    if (!ref.read(isSignedInProvider)) return;
    final review = ref.read(playReviewProvider);
    if (!review.mayAsk()) return; // switch off (default): no wait, nothing
    await Future<void>.delayed(reviewCalm);
    await review.ask(() => context.mounted && _calm(context));
  } catch (e) {
    appLog.info('play review: ${e.runtimeType}');
  }
}

/// This screen is on top: no sheet, dialog or other page over it, in its
/// own navigator or the ones around it, its tab is the open one, and the
/// app is in front.
bool _calm(BuildContext context) {
  final life = WidgetsBinding.instance.lifecycleState;
  if (life != null && life != AppLifecycleState.resumed) return false;
  if (!TickerMode.valuesOf(context).enabled) return false;
  BuildContext? at = context;
  while (at != null) {
    if (!(ModalRoute.of(at)?.isCurrent ?? true)) return false;
    // not Navigator.of: from a navigator's own context it answers itself
    at = at.findAncestorStateOfType<NavigatorState>()?.context;
  }
  return true;
}
