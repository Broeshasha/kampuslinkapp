import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fhemt_strings.dart';

/// Game sounds (our own synthesized files in assets/sounds, 76 KB total,
/// made by tools/design/make_sounds.py). Silent when the phone is on
/// silent / vibrate (respectSilence) and when the student turns sounds off
/// in Settings. Never throws: a sound is a comfort, never a crash.
abstract final class GameSounds {
  static const _prefsKey = 'p2_sounds';

  /// On by default; the Settings switch changes it.
  static final enabled = ValueNotifier<bool>(true);

  /// Tests and the screenshot run turn this off (no audio plugin there).
  static bool available =
      kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');

  static final Map<String, AudioPlayer> _players = {};
  static bool _loaded = false;

  /// Read the saved choice at start-up (main(): prefs already open). Before
  /// 8 Dec nothing read it, so "sounds off" came back on after a restart.
  static void init(SharedPreferences prefs) {
    _loaded = true;
    try {
      enabled.value = prefs.getBool(_prefsKey) ?? true;
    } catch (_) {}
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_prefsKey) ?? true;
    } catch (_) {}
  }

  static Future<void> setEnabled(bool on) async {
    enabled.value = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, on);
    } catch (_) {}
  }

  static Future<void> right() => _play('right');
  static Future<void> wrong() => _play('wrong');
  static Future<void> combo() => _play('combo');
  static Future<void> win() => _play('win');

  static Future<void> _play(String name) async {
    if (!available || !enabled.value) return;
    try {
      var p = _players[name];
      if (p == null) {
        p = _players[name] = AudioPlayer();
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setAudioContext(
          AudioContextConfig(
            respectSilence: true,
            focus: AudioContextConfigFocus.mixWithOthers,
          ).build(),
        );
      }
      await p.stop();
      await p.play(AssetSource('sounds/$name.wav'), volume: 0.7);
    } catch (error) {
      if (kDebugMode) debugPrint('sound $name: $error');
    }
  }
}

/// Settings row: "Game sounds" on / off.
class GameSoundsTile extends StatelessWidget {
  const GameSoundsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: GameSounds.enabled,
      builder: (context, on, _) => SwitchListTile(
        value: on,
        onChanged: GameSounds.setEnabled,
        secondary: Icon(
          on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
        ),
        title: Text(s.gameSounds),
        subtitle: Text(s.gameSoundsHint),
      ),
    );
  }
}
