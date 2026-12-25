import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/connectivity/connectivity.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../providers.dart' show kampusApiProvider;
import '../reminders/exact_plan.dart' show algiersDayKey;

/// The three quiet invitations (founder, 24 Dec 2026). Names = SQL 197.
enum PromptKind {
  /// «Tu veux un rappel demain à 18:30 ?»
  notifSheet('notif_sheet', max: 5, gapDays: 3),

  /// Home card «Active les rappels» (Android no longer shows its popup)
  notifCard('notif_card', max: 5, gapDays: 3),

  /// «Rejoins la chaîne Fhemt sur Telegram»
  telegram('telegram', max: 3, gapDays: 14);

  const PromptKind(this.id, {required this.max, required this.gapDays});
  final String id;
  final int max, gapDays;
}

typedef PromptRpc = Future<Map<String, dynamic>> Function(String, [Map<String, dynamic>?]);

/// One sheet per session: a session = this run of the app, or a new visit
/// 6 hours after the last sheet (a phone may keep the app for days).
class PromptSession {
  static DateTime? _last;
  static bool usedAt(DateTime now) =>
      _last != null && now.difference(_last!) < const Duration(hours: 6);
  static void use(DateTime now) {
    _last = now;
    noteShown(now);
  }

  /// A prompt was on screen today (also ones the student opened, like the
  /// rules of the public parts): the Play rating is not asked that day.
  /// Kept on the phone, so closing the app does not forget it.
  static void noteShown([DateTime? now]) {
    SharedPreferences.getInstance()
        .then((p) => p.setString(_anyDayKey, algiersDayKey(now ?? DateTime.now())))
        .ignore();
  }

  static const _anyDayKey = 'prompt_any_day';
  static bool shownOn(SharedPreferences p, DateTime now) => p.getString(_anyDayKey) == algiersDayKey(now);

  /// The day the Play rating was asked: nothing else of ours that day.
  static const reviewDayKey = 'prompt_review_day';
  static bool reviewOn(SharedPreferences p, DateTime now) => p.getString(reviewDayKey) == algiersDayKey(now);
  static void reset() => _last = null;
}

/// The rules live on the SERVER (SQL 197: a reinstall does not start again
/// from zero). The phone keeps its own copy, for two reasons: no useless
/// call, and the notification sheet / card still work offline or before the
/// SQL has run. Telegram NEVER shows without the server's yes (its link and
/// its switch come from there too).
class Prompts {
  Prompts(this._prefs, this._rpc, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final SharedPreferences _prefs;
  final PromptRpc? Function() _rpc;
  final DateTime Function() _clock;

  static const blockedKey = 'prompt_notif_blocked_v1';
  static const denialsKey = 'prompt_notif_denials_v1';
  static String _n(PromptKind k) => 'prompt_${k.id}_n';
  static String _day(PromptKind k) => dayKey(k);
  static String dayKey(PromptKind k) => 'prompt_${k.id}_day';
  static String _closed(PromptKind k) => 'prompt_${k.id}_closed';
  static const _joined = 'prompt_telegram_joined';

  String get _today => algiersDayKey(_clock());
  int shown(PromptKind k) => _prefs.getInt(_n(k)) ?? 0;
  bool shownToday(PromptKind k) => _prefs.getString(_day(k)) == _today;

  /// Android refuses to show its popup again: only the settings page helps.
  bool get blocked => _prefs.getBool(blockedKey) ?? false;
  Future<void> setBlocked(bool v) async {
    if (v) {
      await _prefs.setBool(blockedKey, true);
    } else if (blocked || _prefs.containsKey(denialsKey)) {
      await _prefs.remove(blockedKey);
      await _prefs.remove(denialsKey);
    }
  }

  /// Another notification sheet was shown today (Night Battle, study time,
  /// channel...): no Telegram sheet the same day.
  Future<void> noteNotifSheet() => _prefs.setString(_day(PromptKind.notifSheet), _today);

  /// The phone's own copy of the rules. Pure reads.
  bool localOk(PromptKind k) {
    if (_prefs.getString(PromptSession.reviewDayKey) == _today) return false;
    if (k == PromptKind.telegram && (_prefs.getBool(_joined) ?? false)) return false;
    if (k == PromptKind.telegram && shownToday(PromptKind.notifSheet)) return false;
    if (k == PromptKind.notifSheet && shownToday(PromptKind.telegram)) return false;
    if (shown(k) >= k.max && !(k == PromptKind.notifCard && shownToday(k))) return false;
    final last = DateTime.tryParse(_prefs.getString(_day(k)) ?? '');
    if (last == null) return true;
    if (k == PromptKind.notifCard && shownToday(k)) return _prefs.getString(_closed(k)) != _today;
    return DateTime.parse(_today).difference(last).inDays >= k.gapDays;
  }

  /// May it show now? Yes = already counted (server and phone).
  Future<({bool show, String? url})> claim(PromptKind k) async {
    const no = (show: false, url: null);
    if (!localOk(k)) return no;
    final rpc = _rpc();
    Map<String, dynamic>? r;
    if (rpc != null) {
      try {
        r = await rpc('prompt_claim', {'p_kind': k.id}).timeout(const Duration(seconds: 5));
      } catch (e) {
        appLog.info('prompt ${k.id}: ${e.runtimeType}'); // offline, or SQL 197 not there yet
      }
    }
    final answered = r != null && r['ok'] == true;
    if (answered && r['show'] != true) {
      if (r['why'] == 'joined') await _prefs.setBool(_joined, true);
      return no;
    }
    final url = answered && r['url'] is String ? r['url'] as String : null;
    if (k == PromptKind.telegram && (url == null || !url.startsWith('https://t.me/'))) return no;
    if (!(k == PromptKind.notifCard && shownToday(k))) await _prefs.setInt(_n(k), shown(k) + 1);
    await _prefs.setString(_day(k), _today);
    return (show: true, url: url);
  }

  /// Totals only on the server (accepted / refused per day). Never throws.
  Future<void> answer(PromptKind k, bool accepted) async {
    try {
      await _prefs.setString(_closed(k), _today);
      if (k == PromptKind.telegram && accepted) await _prefs.setBool(_joined, true);
      await _rpc()?.call('prompt_answer', {
        'p_kind': k.id,
        'p_answer': accepted ? 'accepted' : 'refused',
      });
    } catch (e) {
      appLog.info('prompt answer ${k.id}: ${e.runtimeType}');
    }
  }
}

final promptsProvider = Provider<Prompts>(
  (ref) => Prompts(
    ref.watch(sharedPrefsProvider),
    () => ref.mounted && ref.read(isOnlineProvider) ? ref.read(kampusApiProvider)?.notifRpc : null,
  ),
);
