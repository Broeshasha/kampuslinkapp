import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/phase2_flags.dart';
import '../l10n/locale_controller.dart';
import '../logging/logger.dart';

/// Low-end phones get the lite look automatically (founder 5 Dec: the
/// students' phones are 2-3 GB, the app froze on a Villaon V30).
///
/// Order of the decision:
///   1. the student's own choice (prefs `look_lite_choice`: on / off)
///   2. the server switch `p2_lite_default` (lite for everyone)
///   3. this phone: Android "low RAM device" or <= ~3 GB of RAM
const liteChoiceKey = 'look_lite_choice';
const deviceLowEndKey = 'device_low_end';

/// A phone sold as "3 GB" reports ~2.7-3.1 GB of total memory, a "4 GB"
/// one ~3.5-3.8 GB. The line is between the two.
const lowEndMaxBytes = 3400 * 1024 * 1024;

enum LiteChoice { auto, on, off }

/// true = weak phone. Unknown RAM (web, iOS, an old app) = not low-end.
bool isLowEndDevice({int? totalMemBytes, bool lowRamFlag = false}) {
  if (lowRamFlag) return true;
  final t = totalMemBytes;
  return t != null && t > 0 && t <= lowEndMaxBytes;
}

bool decideLite({
  required LiteChoice choice,
  required bool serverDefault,
  required bool lowEnd,
}) => switch (choice) {
  LiteChoice.on => true,
  LiteChoice.off => false,
  LiteChoice.auto => serverDefault || lowEnd,
};

/// Reads RAM through the small channel in MainActivity.kt. Android only;
/// never throws, never waits more than 8 s (not awaited at start-up). 6 Dec:
/// 2 s timed out on the Villaon V30 at start-up (debug log 22:30:11), so the
/// 2 GB phone did not get the lite look on its first run.
typedef MemoryProbe = Future<Map<Object?, Object?>?> Function();

const _channel = MethodChannel('fhemt/device');

Future<Map<Object?, Object?>?> _androidProbe() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  return _channel
      .invokeMapMethod<Object?, Object?>('memory')
      .timeout(const Duration(seconds: 8));
}

/// Is this phone low-end? First value: what we found on the last run
/// (prefs), so the first frame already has the right look; then
/// [detect] refreshes it once per run.
class DeviceLowEnd extends Notifier<bool> {
  @override
  bool build() {
    final v = ref.read(sharedPrefsProvider).getBool(deviceLowEndKey) ?? false;
    if (v) applyLowEndLimits();
    return v;
  }

  Future<void> detect({MemoryProbe? probe}) async {
    try {
      final m = await (probe ?? _androidProbe)();
      if (m == null) return;
      final total = m['totalMem'];
      final low = isLowEndDevice(
        totalMemBytes: total is num ? total.toInt() : null,
        lowRamFlag: m['lowRam'] == true,
      );
      appLog.info(
        'device: ram ${total is num ? (total / (1 << 20)).round() : '?'} MB, '
        'lowRam ${m['lowRam']}, cores ${m['cores']} -> lowEnd $low',
      );
      await ref.read(sharedPrefsProvider).setBool(deviceLowEndKey, low);
      if (low) applyLowEndLimits();
      state = low;
    } catch (error) {
      appLog.warn('device: probe failed ($error)');
    }
  }
}

final deviceLowEndProvider = NotifierProvider<DeviceLowEnd, bool>(
  DeviceLowEnd.new,
);

class LiteChoiceController extends Notifier<LiteChoice> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  LiteChoice build() => switch (_prefs.getString(liteChoiceKey)) {
    'on' => LiteChoice.on,
    'off' => LiteChoice.off,
    _ => LiteChoice.auto,
  };

  Future<void> set(LiteChoice c) async {
    state = c;
    if (c == LiteChoice.auto) {
      await _prefs.remove(liteChoiceKey);
    } else {
      await _prefs.setString(liteChoiceKey, c.name);
    }
  }
}

final liteChoiceProvider = NotifierProvider<LiteChoiceController, LiteChoice>(
  LiteChoiceController.new,
);

/// The look the whole app uses (FhemtDeviceLite at the app root).
final liteLookProvider = Provider<bool>(
  (ref) => decideLite(
    choice: ref.watch(liteChoiceProvider),
    serverDefault: ref.watch(phase2FlagsProvider.select((f) => f.liteDefault)),
    lowEnd: ref.watch(deviceLowEndProvider),
  ),
);

/// Smaller picture memory on weak phones (default 100 MB / 1000 pictures).
void applyLowEndLimits() {
  try {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = 40 << 20;
    cache.maximumSize = 300;
  } catch (_) {
    // no binding yet (tests): nothing to limit
  }
}
