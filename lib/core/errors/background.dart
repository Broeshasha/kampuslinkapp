import 'dart:async';

import '../logging/logger.dart';

/// Work nobody waits for (saving an answer, a sync). An error is logged as
/// NON-fatal with [reason] instead of escaping as an uncaught error.
void inBackground(Future<void> work, String reason) {
  unawaited(
    work.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) =>
          appLog.error(error, stack, reason: reason),
    ),
  );
}
