import 'package:flutter/widgets.dart';

import '../../ui/friendly_error.dart';
import '../logging/logger.dart';
import 'isolate_errors.dart';

/// Global safety net: framework errors (non-fatal: the app keeps running),
/// async errors outside Flutter and errors that escape the main isolate
/// (non-fatal too: the app keeps running, a real process crash is still
/// recorded by Crashlytics itself), and widget build crashes (friendly box instead of the red
/// screen). Everything goes to appLog -> Crashlytics (kept in memory
/// until Crashlytics is ready after the first frame).
void installErrorHandlers({bool listenIsolate = true}) {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    appLog.error(
      details.exception,
      details.stack,
      reason: 'flutter: ${details.context?.toDescription() ?? 'unknown'}',
    );
  };
  WidgetsBinding.instance.platformDispatcher.onError = handlePlatformError;
  if (listenIsolate) {
    listenIsolateErrors(
      (error, stack) =>
          appLog.error(error, stack, reason: 'isolate'),
    );
  }
  ErrorWidget.builder = (details) => FriendlyBuildError(details: details);
}

/// Async errors no zone caught (non-fatal: the app keeps running).
/// true = handled.
bool handlePlatformError(Object error, StackTrace stack) {
  appLog.error(error, stack, reason: 'platform');
  return true;
}
