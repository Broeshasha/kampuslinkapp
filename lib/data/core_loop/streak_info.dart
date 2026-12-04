import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/streak.dart' show StreakDay;
import '../providers.dart';

/// get_streak() (SQL 77/79/97), as the streak flame and sheet need it.
class StreakInfo {
  const StreakInfo({
    this.rule = 'any',
    this.current = 0,
    this.longest = 0,
    this.answersToday = 0,
    this.needAnswers = 5,
    this.todayDone = false,
    this.paused = false,
    this.daily5Today = false,
    this.freezes = 0,
    this.freezeCap = 3,
    this.repairStreak,
    this.repairUntil,
    this.nextMilestone,
    this.surpriseWeek = false,
    this.daily5Week = 0,
    this.toCelebrate = const [],
    this.week = const [],
  });

  factory StreakInfo.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    final today = j['today'] is Map ? j['today'] as Map : const {};
    final repair = j['repair'] is Map ? j['repair'] as Map : null;
    return StreakInfo(
      rule: '${j['rule'] ?? 'any'}',
      current: n(j['current']),
      longest: n(j['longest']),
      answersToday: n(today['answers']),
      needAnswers: today['need_answers'] == null ? 5 : n(today['need_answers']),
      todayDone: today['done'] == true,
      paused: today['paused'] == true,
      daily5Today: today['daily5'] == true,
      freezes: n(j['freezes']),
      freezeCap: j['freeze_cap'] == null ? 3 : n(j['freeze_cap']),
      repairStreak: repair == null ? null : n(repair['streak']),
      repairUntil: repair == null
          ? null
          : DateTime.tryParse('${repair['until']}'),
      nextMilestone: j['next_milestone'] == null
          ? null
          : n(j['next_milestone']),
      surpriseWeek: j['surprise_week'] == true,
      daily5Week: n(j['daily5_week']),
      toCelebrate: [
        if (j['to_celebrate'] is List)
          for (final m in j['to_celebrate'] as List) n(m),
      ],
      week: [
        if (j['week'] is List)
          for (final d in j['week'] as List)
            streakDayFor(d is Map ? '${d['state']}' : ''),
      ],
    );
  }

  final String rule;
  final int current, longest, answersToday, needAnswers, freezes, freezeCap;
  final bool todayDone, paused, daily5Today, surpriseWeek;
  final int? repairStreak, nextMilestone;
  final DateTime? repairUntil;
  final int daily5Week;
  final List<int> toCelebrate;
  final List<StreakDay> week;

  /// 0..1 for the flame ring: today's answers towards the day's goal.
  double get todayProgress => todayDone
      ? 1
      : needAnswers <= 0
      ? 0
      : (answersToday / needAnswers).clamp(0, 1).toDouble();
}

StreakDay streakDayFor(String state) => switch (state) {
  'done' => StreakDay.done,
  'freeze' => StreakDay.freeze,
  'pause' => StreakDay.pause,
  'today' => StreakDay.today,
  'missed' => StreakDay.missed,
  _ => StreakDay.empty,
};

const _cacheKey = 'streak_cache';

/// The last get_streak answer: shown at once (offline too), then refreshed.
class StreakController extends AsyncNotifier<StreakInfo?> {
  Map<String, dynamic>? _cached() {
    try {
      final raw = ref.read(sharedPrefsProvider).getString(_cacheKey);
      final v = raw == null ? null : jsonDecode(raw);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<StreakInfo?> build() async {
    ref.watch(authControllerProvider.select((a) => a.userId));
    final cached = _cached();
    unawaited(Future.microtask(refresh));
    return cached == null ? null : StreakInfo.fromJson(cached);
  }

  /// From the server; keeps the last copy when offline.
  Future<void> refresh() async {
    final api = ref.read(kampusApiProvider);
    if (api == null) return;
    try {
      final j = await api.getStreak();
      await ref.read(sharedPrefsProvider).setString(_cacheKey, jsonEncode(j));
      if (ref.mounted) state = AsyncData(StreakInfo.fromJson(j));
    } catch (_) {
      // offline / server busy: the cached copy stays
    }
  }

  /// Marks a milestone celebrated (once across phones).
  Future<void> celebrated(int milestone) async {
    final api = ref.read(kampusApiProvider);
    if (api == null) return;
    try {
      await api.celebrateMilestone(milestone);
    } catch (_) {}
    await refresh();
  }
}

final streakProvider = AsyncNotifierProvider<StreakController, StreakInfo?>(
  StreakController.new,
);
