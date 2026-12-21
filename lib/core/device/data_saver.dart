import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/locale_controller.dart' show sharedPrefsProvider;
import 'device_class.dart' show liteLookProvider;
import 'device_net.dart';

/// Data saver (polish 8). On mobile data: no automatic big downloads or
/// prefetch (lessons are fetched when the student opens or asks for them),
/// brain files checked once a week instead of daily, smaller pictures.
/// Default: ON on lite phones, OFF elsewhere; the student can change it.
const dataSaverKey = 'data_saver';

class DataSaverChoice extends Notifier<bool?> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  bool? build() => switch (_prefs.getString(dataSaverKey)) {
    'on' => true,
    'off' => false,
    _ => null,
  };

  Future<void> set(bool on) async {
    state = on;
    await _prefs.setString(dataSaverKey, on ? 'on' : 'off');
  }
}

final dataSaverChoiceProvider = NotifierProvider<DataSaverChoice, bool?>(DataSaverChoice.new);

/// The setting as it applies now (the choice, else the lite look).
final dataSaverProvider = Provider<bool>(
  (ref) => ref.watch(dataSaverChoiceProvider) ?? ref.watch(liteLookProvider),
);

/// "Saving data right now" = data saver on AND the phone on mobile data
/// (or Android's own Data Saver). Read at most once a minute.
class SavingData {
  SavingData._();

  static DateTime? _at;
  static bool _metered = false;

  /// Tests replace it.
  static Future<DeviceNet> Function() read = () => readDeviceNet();

  static Future<bool> now(bool saverOn) async {
    if (!saverOn) return false;
    final t = DateTime.now();
    if (_at == null || t.difference(_at!) > const Duration(minutes: 1)) {
      final n = await read();
      _metered = (n.metered ?? false) || (n.dataSaver ?? false);
      _at = t;
    }
    return _metered;
  }

  /// A network change: read again next time.
  static void forget() => _at = null;
}
