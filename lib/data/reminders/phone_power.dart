import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, immutable;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The phone's side of "will the reminder really ring?": notification
/// permission and battery optimisation (MainActivity.kt, channel
/// `fhemt/power`). A fake in tests. Every method never throws; null =
/// unknown (not Android, old phone, tests).
@immutable
class PowerStatus {
  const PowerStatus({this.optimised, this.brand = '', this.sdk = 0});

  /// true = Android may hold the app's alarms / pushes (battery optimised).
  final bool? optimised;

  /// Build.BRAND / MANUFACTURER, lower case (for the auto-start line).
  final String brand;
  final int sdk;
}

/// Budget brands whose own battery manager also needs "Auto-start" (or
/// "App launch") for alarms and pushes to arrive after the app is closed.
const autoStartBrands = [
  'tecno',
  'infinix',
  'itel',
  'transsion',
  'villaon',
  'condor',
  'xiaomi',
  'redmi',
  'poco',
  'oppo',
  'realme',
  'vivo',
  'huawei',
  'honor',
  'oneplus',
];

bool needsAutoStart(String brand) {
  final b = brand.toLowerCase();
  return autoStartBrands.any(b.contains);
}

abstract interface class PhonePower {
  Future<PowerStatus?> status();

  /// The app's own settings page (Battery, Auto-start). Never throws.
  Future<void> openAppSettings();

  /// Android 13+ notification permission: true / false, null = unknown.
  Future<bool?> notificationsAllowed();

  /// Shows Android's notification dialog when the permission is missing.
  Future<void> ensureNotifications();
}

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class AndroidPhonePower implements PhonePower {
  static const _channel = MethodChannel('fhemt/power');

  AndroidFlutterLocalNotificationsPlugin? get _notif =>
      FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  @override
  Future<PowerStatus?> status() async {
    if (!_android) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      if (m == null) return null;
      final brand = '${m['brand'] ?? ''} ${m['manufacturer'] ?? ''}'
          .trim()
          .toLowerCase();
      final opt = m['optimised'];
      final sdk = m['sdk'];
      return PowerStatus(
        optimised: opt is bool ? opt : null,
        brand: brand,
        sdk: sdk is int ? sdk : 0,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> openAppSettings() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }

  @override
  Future<bool?> notificationsAllowed() async {
    if (!_android) return null;
    try {
      return await _notif?.areNotificationsEnabled();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> ensureNotifications() async {
    if (!_android) return;
    try {
      if (await notificationsAllowed() == false) {
        await _notif?.requestNotificationsPermission();
      }
    } catch (_) {}
  }
}

final phonePowerProvider = Provider<PhonePower>((ref) => AndroidPhonePower());
