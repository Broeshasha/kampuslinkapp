import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:shared_preferences/shared_preferences.dart';

import 'fhemt_strings.dart';

/// Every vibration of the app goes through here (premium feel, Home v2
/// part 3): light on buttons and tabs, success / error in games. One
/// Settings switch "Vibration" (Me > settings, next to "Game sounds")
/// turns them all off. Never throws.
abstract final class Haptics {
  static const prefsKey = 'p2_haptics';

  /// On by default; the Settings switch changes it.
  static final enabled = ValueNotifier<bool>(true);

  /// Read the saved choice (main(), prefs already open: no wait).
  static void init(SharedPreferences prefs) {
    try {
      enabled.value = prefs.getBool(prefsKey) ?? true;
    } catch (_) {}
  }

  static Future<void> setEnabled(bool on) async {
    enabled.value = on;
    if (on) await HapticFeedback.selectionClick().catchError((Object _) {});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsKey, on);
    } catch (_) {}
  }

  /// A button / tile press.
  static Future<void> light() => _run(HapticFeedback.lightImpact);

  /// A tab, a chip, a choice.
  static Future<void> selection() => _run(HapticFeedback.selectionClick);
  static Future<void> medium() => _run(HapticFeedback.mediumImpact);
  static Future<void> heavy() => _run(HapticFeedback.heavyImpact);
  static Future<void> vibrate() => _run(HapticFeedback.vibrate);

  /// A right answer, a level done.
  static Future<void> success() => _run(HapticFeedback.lightImpact);

  /// A wrong answer.
  static Future<void> error() => _run(HapticFeedback.heavyImpact);

  static Future<void> _run(Future<void> Function() f) async {
    if (!enabled.value) return;
    try {
      await f();
    } catch (_) {}
  }
}

/// Settings row: "Vibration" on / off.
class HapticsTile extends StatelessWidget {
  const HapticsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: Haptics.enabled,
      builder: (context, on, _) => SwitchListTile(
        key: const ValueKey('settings-vibration'),
        value: on,
        onChanged: Haptics.setEnabled,
        secondary: Icon(
          on ? Icons.vibration_rounded : Icons.mobile_off_rounded,
        ),
        title: Text(s.vibration),
        subtitle: Text(s.vibrationHint),
      ),
    );
  }
}
