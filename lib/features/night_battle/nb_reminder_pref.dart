import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;

/// The student's Night Battle reminder choice, stored on this phone only.
/// The lobby writes it; the reminders code (another part of the app) reads
/// [nbReminderPrefsProvider] and schedules the local notification
/// (20:20 for a 20:30 game). Nothing here schedules anything.
class NbReminderPrefs {
  const NbReminderPrefs({this.everyNight = false, this.tonightDays = const {}});

  /// "Remind me every night".
  final bool everyNight;

  /// Days ("YYYY-MM-DD", Algiers) with "Remind me tonight" on.
  final Set<String> tonightDays;
}

/// SharedPreferences keys (stable: the reminders code may read them too).
const nbRemindEveryNightKey = 'nb_remind_every_night';
const nbRemindDaysKey = 'nb_remind_days';

class NbReminderPrefsController extends Notifier<NbReminderPrefs> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  NbReminderPrefs build() {
    final p = ref.watch(sharedPrefsProvider);
    return NbReminderPrefs(
      everyNight: p.getBool(nbRemindEveryNightKey) ?? false,
      tonightDays: {...?p.getStringList(nbRemindDaysKey)},
    );
  }

  /// "Remind me tonight" for [day] on / off. Keeps the last 14 days only.
  Future<void> setTonight(String day, bool on) async {
    final days = {...state.tonightDays};
    on ? days.add(day) : days.remove(day);
    final kept = (days.toList()..sort()).reversed.take(14).toSet();
    state = NbReminderPrefs(everyNight: state.everyNight, tonightDays: kept);
    await _prefs.setStringList(nbRemindDaysKey, kept.toList()..sort());
  }

  Future<void> setEveryNight(bool on) async {
    state = NbReminderPrefs(everyNight: on, tonightDays: state.tonightDays);
    await _prefs.setBool(nbRemindEveryNightKey, on);
  }
}

final nbReminderPrefsProvider =
    NotifierProvider<NbReminderPrefsController, NbReminderPrefs>(NbReminderPrefsController.new);

/// Should the phone remind the student on [day] ("YYYY-MM-DD")?
bool nbRemindOn(NbReminderPrefs p, String day) => p.everyNight || p.tonightDays.contains(day);
