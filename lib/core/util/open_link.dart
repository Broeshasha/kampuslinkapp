import 'package:url_launcher/url_launcher.dart';

import '../logging/logger.dart';

/// Opens a link outside the app. A phone with no app for it (no mail app,
/// no browser) gives false instead of an uncaught error.
Future<bool> openLink(
  Uri uri, {
  LaunchMode mode = LaunchMode.externalApplication,
}) async {
  try {
    return await launchUrl(uri, mode: mode);
  } catch (error, stack) {
    // the scheme only: a share link may hold the student's own text
    appLog.error('no app for ${uri.scheme}: ${error.runtimeType}', stack, reason: 'open link');
    return false;
  }
}
