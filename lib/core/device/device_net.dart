import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's network kind and free storage (MainActivity.kt 'network',
/// the same call the videos use). Never throws; unknown = null fields.
class DeviceNet {
  const DeviceNet({this.metered, this.dataSaver, this.freeBytes});

  /// true = mobile data (or any paid network); false = Wi-Fi.
  final bool? metered;

  /// Android's own Data Saver is on for this app.
  final bool? dataSaver;

  /// Free storage in bytes.
  final int? freeBytes;
}

const _device = MethodChannel('fhemt/device');

/// Tests replace it.
Future<DeviceNet> Function() readDeviceNet = _read;

Future<DeviceNet> _read() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return const DeviceNet();
  }
  try {
    final m = await _device
        .invokeMapMethod<Object?, Object?>('network')
        .timeout(const Duration(seconds: 3));
    final free = m?['freeBytes'];
    final metered = m?['metered'];
    final saver = m?['dataSaver'];
    return DeviceNet(
      metered: metered is bool ? metered : null,
      dataSaver: saver is bool ? saver : null,
      freeBytes: free is num ? free.toInt() : null,
    );
  } catch (_) {
    return const DeviceNet();
  }
}

/// Free storage (bytes); null = unknown.
Future<int?> readFreeBytes() async => (await readDeviceNet()).freeBytes;
