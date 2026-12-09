import 'package:flutter/widgets.dart';

import '../../ui/friendly_error.dart';
import '../logging/logger.dart';
import 'isolate_errors.dart';

/// Global safety net: framework errors (non-fatal: the app keeps running),
/// async errors outside Flutter (fatal), errors that escape the main
/// isolate, and widget build crashes (friendly box instead of the red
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
          appLog.error(error, stack, fatal: true, reason: 'isolate'),
    );
  }
  ErrorWidget.builder = (details) => FriendlyBuildError(details: details);
}

/// Async errors no zone caught (fatal in Crashlytics). true = handled.
bool handlePlatformError(Object error, StackTrace stack) {
  appLog.error(error, stack, fatal: true, reason: 'platform');
  return true;
}
