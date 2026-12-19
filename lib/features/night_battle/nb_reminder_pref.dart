import 'package:flutter/foundation.dart' show immutable, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'nb_repository.dart' show nbNowProvider;

/// The student's Night Battle reminder choice. SHARED with the Night
/// Battle screens (they write it: «ذكّرني الليلة» / «كل ليلة») and the
/// exact reminders (they read it: local 20:20 reminder + FCM topics).
/// Keep this API exactly as it is.
///
/// Stored on the phone only (shared_preferences), so the background
/// isolates (WorkManager, FCM) read the same keys.
const nbRemindEveryNightKey = 'nb_remind_every_night_v1';
const nbRemindTonightKey = 'nb_remind_tonight_days_v1';

@immutable
class NbReminderPrefs {
  const NbReminderPrefs({this.everyNight = false, this.tonightDays = const {}});

  /// Remind me every night with a game.
  final bool everyNight;

  /// Algiers days ('YYYY-MM-DD') with a one-time «remind me tonight».
  final Set<String> tonightDays;

  /// Is the reminder on for [day] ('YYYY-MM-DD')?
  bool remindOn(String day) => everyNight || tonightDays.contains(day);

  /// Any reminder on, now or later (FCM topics: subscribed).
  bool get any => everyNight || tonightDays.isNotEmpty;

  static NbReminderPrefs read(SharedPreferences prefs) => NbReminderPrefs(
    everyNight: prefs.getBool(nbRemindEveryNightKey) ?? false,
    tonightDays: (prefs.getStringList(nbRemindTonightKey) ?? const []).toSet(),
  );

  @override
  bool operator ==(Object other) =>
      other is NbReminderPrefs &&
      other.everyNight == everyNight &&
      setEquals(other.tonightDays, tonightDays);

  @override
  int get hashCode =>
      Object.hash(everyNight, Object.hashAllUnordered(tonightDays));
}

class NbReminderPrefsNotifier extends Notifier<NbReminderPrefs> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  NbReminderPrefs build() => NbReminderPrefs.read(_prefs);

  bool get remindEveryNight => state.everyNight;

  bool remindTonight(String day) => state.tonightDays.contains(day);

  Future<void> setEveryNight(bool on) async {
    state = NbReminderPrefs(everyNight: on, tonightDays: state.tonightDays);
    await _prefs.setBool(nbRemindEveryNightKey, on);
  }

  /// [day] = the Algiers day 'YYYY-MM-DD'. Days older than 3 days are
  /// dropped (the list never grows).
  Future<void> setTonight(String day, bool on) async {
    final days = {...state.tonightDays};
    on ? days.add(day) : days.remove(day);
    // the Night Battle clock (tests set it), not DateTime.now()
    final cut = ref.read(nbNowProvider)().subtract(const Duration(days: 3));
    days.removeWhere((d) {
      final t = DateTime.tryParse(d);
      return t == null || t.isBefore(cut);
    });
    state = NbReminderPrefs(everyNight: state.everyNight, tonightDays: days);
    await _prefs.setStringList(nbRemindTonightKey, days.toList()..sort());
  }
}

final nbReminderPrefsProvider =
    NotifierProvider<NbReminderPrefsNotifier, NbReminderPrefs>(
      NbReminderPrefsNotifier.new,
    );
