import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/logger.dart';
import '../../ui/fhemt/fhemt_strings.dart';

/// The phone's notification permission (Android 13+: POST_NOTIFICATIONS).
/// A fake in tests.
abstract interface class NotifPermission {
  /// true / false; null = not Android (nothing to ask).
  Future<bool?> allowed();

  /// Android's dialog. true = allowed now.
  Future<bool> request();

  /// The app's notification settings page (the student decides there).
  Future<void> openSettings();
}

class AndroidNotifPermission implements NotifPermission {
  static const _channel = MethodChannel('fhemt/power');

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _notif =>
      FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  @override
  Future<bool?> allowed() async {
    if (!_android) return null;
    try {
      return await _notif?.areNotificationsEnabled();
    } catch (error) {
      appLog.warn('notif permission: check failed ($error)');
      return null;
    }
  }

  @override
  Future<bool> request() async {
    if (!_android) return true;
    try {
      return await _notif?.requestNotificationsPermission() ?? false;
    } catch (error) {
      appLog.warn('notif permission: ask failed ($error)');
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    if (!_android) return;
    try {
      final ok = await _channel.invokeMethod<bool>('openNotificationSettings');
      if (ok == true) return;
    } catch (_) {}
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }
}

final notifPermissionProvider = Provider<NotifPermission>(
  (ref) => AndroidNotifPermission(),
);

/// Every «Remind me» first (founder 6 Dec, Villaon V30: POST_NOTIFICATIONS
/// was never granted, no alarm was planned, yet «Remind me» said yes).
/// Allowed -> true. Missing -> Android's dialog. Refused -> false, a clear
/// message with a button to the app's notification settings; the caller
/// keeps its switch OFF.
Future<bool> ensureNotifPermission(BuildContext context, WidgetRef ref) async {
  final p = ref.read(notifPermissionProvider);
  final now = await p.allowed();
  if (now != false) return true; // allowed, or nothing to ask (not Android)
  if (await p.request()) return true;
  appLog.warn('notif permission: refused, reminder stays off');
  if (context.mounted) {
    final s = FhemtStrings.of(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        key: const ValueKey('notif-off'),
        duration: const Duration(seconds: 8),
        content: Text(s.notifOff),
        action: SnackBarAction(label: s.settings, onPressed: p.openSettings),
      ),
    );
  }
  return false;
}
