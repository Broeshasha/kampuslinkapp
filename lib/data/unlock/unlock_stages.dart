import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../catalog/catalog.dart' show catalogValueProvider;
import '../core_loop/streak_info.dart' show streakProvider;

/// «Unlock as you go» (launch job 7). Things appear step by step; NEVER
/// locked: lessons, chapters, mock exams, downloads, Reels, streak, Me /
/// settings / save progress / report / block. Locked = hidden, not greyed.
///
///  1 after onboarding: first match, short Home (spotlight max 2, Daily 5 card)
///  2 first Daily 5 done: reminder prompt, first channel suggestion
///  3 2nd study day: challenge a friend, freezes explained, Live tonight card
///  4 3-day streak: challenges board (Winter Challenge); groups / rooms later
///  5 7-day streak: leagues / divisions, build-your-own quiz
///
/// Each stage also opens by itself N days after install (app_config
/// unlock_stages can change the numbers). Counted on the phone; existing
/// students see everything; Settings "Show me everything".
class UnlockRules {
  const UnlockRules({
    this.streakFor4 = 3,
    this.streakFor5 = 7,
    this.studyDaysFor3 = 2,
    this.fallbackDays = const {2: 1, 3: 3, 4: 7, 5: 14},
  });

  factory UnlockRules.fromConfig(Object? v) {
    final m = v is Map ? v : const {};
    int n(Object? x, int d) => x is int && x >= 0 ? x : d;
    final f = m['fallback_days'] is Map ? m['fallback_days'] as Map : const {};
    return UnlockRules(
      streakFor4: n(m['streak_for_4'], 3),
      streakFor5: n(m['streak_for_5'], 7),
      studyDaysFor3: n(m['study_days_for_3'], 2),
      fallbackDays: {
        for (final s in const [2, 3, 4, 5])
          s: n(f['$s'], const {2: 1, 3: 3, 4: 7, 5: 14}[s]!),
      },
    );
  }

  final int streakFor4, streakFor5, studyDaysFor3;
  final Map<int, int> fallbackDays;

  /// The stage the student's own progress has reached (before the days
  /// fallback), and the reason.
  int byAction({
    required bool daily5Done,
    required int studyDays,
    required int streak,
  }) {
    if (streak >= streakFor5) return 5;
    if (streak >= streakFor4) return 4;
    if (studyDays >= studyDaysFor3) return 3;
    if (daily5Done) return 2;
    return 1;
  }

  int byTime(int daysSinceInstall) {
    var s = 1;
    for (final e in fallbackDays.entries) {
      if (daysSinceInstall >= e.value && e.key > s) s = e.key;
    }
    return s;
  }
}

/// What the phone knows, saved in shared prefs.
class UnlockState {
  const UnlockState({
    required this.stage,
    this.everything = false,
    this.newStage,
  });

  /// 1..5 (5 = everything).
  final int stage;

  /// Existing student or "Show me everything": nothing is hidden.
  final bool everything;

  /// A stage just reached and not yet shown as "New" (one moment per session).
  final int? newStage;

  bool has(int s) => everything || stage >= s;
}

const unlockKey = 'unlock_v1';

/// Called once at app start, BEFORE any sign-in: the first run of this
/// version decides. A phone that already had a signed-in student = an
/// existing student: everything unlocked. A new install: stage 1, from today.
Future<void> initUnlock(SharedPreferences prefs, {DateTime? now}) async {
  if (prefs.getString(unlockKey) != null) return;
  final existing = prefs.getString('auth_last_uid') != null;
  final d = now ?? DateTime.now();
  await prefs.setString(
    unlockKey,
    jsonEncode({
      'installed': UnlockController._day(d),
      'stage': existing ? 5 : 1,
      'everything': existing,
      'study_days': <String>[],
    }),
  );
}

class UnlockController extends Notifier<UnlockState> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  /// Debug-only time travel (days added to "now") for the stage walk.
  static int debugDaysOffset = 0;

  DateTime _now() =>
      DateTime.now().add(Duration(days: kDebugMode ? debugDaysOffset : 0));

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> _saved() {
    try {
      final v = jsonDecode(_prefs.getString(unlockKey) ?? '{}');
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _save(Map<String, dynamic> m) =>
      _prefs.setString(unlockKey, jsonEncode(m));

  @override
  UnlockState build() {
    final m = _saved();
    // the streak (server) can move the stage when it arrives
    ref.listen(streakProvider, (_, next) {
      final s = next.value;
      if (s != null) evaluate(streak: s.current);
    });
    return UnlockState(
      stage: (m['stage'] as int?) ?? 5,
      everything: m.isEmpty || m['everything'] == true,
    );
  }

  UnlockRules get _rules => UnlockRules.fromConfig(
    ref.read(catalogValueProvider)?.config['unlock_stages'],
  );

  /// A study day (an answer, a lesson, a Daily 5): counted once per day.
  Future<void> studied() async {
    final m = _saved();
    final days = {
      ...((m['study_days'] as List?) ?? const []).map((e) => '$e'),
      _day(_now()),
    };
    m['study_days'] = days.toList()..sort();
    await _save(m);
    await evaluate();
  }

  Future<void> daily5Done() async {
    final m = _saved()..['daily5_done'] = true;
    await _save(m);
    await studied();
  }

  /// Recomputes the stage (it only goes up) and logs stage_reached.
  Future<void> evaluate({int? streak}) async {
    final m = _saved();
    if (m.isEmpty) return;
    final rules = _rules;
    final installed = DateTime.tryParse('${m['installed']}') ?? _now();
    final days = _now().difference(installed).inDays;
    final byAction = rules.byAction(
      daily5Done: m['daily5_done'] == true,
      studyDays: ((m['study_days'] as List?) ?? const []).length,
      streak: streak ?? ref.read(streakProvider).value?.current ?? 0,
    );
    final byTime = rules.byTime(days);
    final old = (m['stage'] as int?) ?? 1;
    final next = [old, byAction, byTime].reduce((a, b) => a > b ? a : b);
    if (next == old) return;
    m['stage'] = next;
    await _save(m);
    Analytics.log('stage_reached', {
      'stage': next,
      'days': days,
      'by': byAction >= byTime ? 'action' : 'time',
    });
    if (ref.mounted) {
      state = UnlockState(
        stage: next,
        everything: state.everything,
        newStage: next,
      );
    }
  }

  /// The "New" moment was shown (once per session, never blocking).
  void newShown() {
    state = UnlockState(stage: state.stage, everything: state.everything);
  }

  /// Settings: "Show me everything".
  Future<void> showEverything(bool on) async {
    final m = _saved()..['everything'] = on;
    await _save(m);
    state = UnlockState(stage: state.stage, everything: on);
  }
}

final unlockProvider = NotifierProvider<UnlockController, UnlockState>(
  UnlockController.new,
);
