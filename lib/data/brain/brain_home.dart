import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/plan_core.dart' show planParams;
import '../../core/auth/auth_controller.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../home/shelves/brain_shelf_ranker.dart';
import '../home/shelves/shelf_ranker.dart' show ShelfRanker;
import 'brain_config.dart';
import 'brain_plan_service.dart' show PlanCardState, brainPlanProvider;

/// Brain V1 stage 3a: is the brain Home order on for this account?
/// SQL 169 brain_home_config() -> {ok, enabled, home_ranker}. Asked at most
/// once a day and only while the brain is on (like brain_config); kept in
/// prefs per account. Never asked / another account / failed = "off"
/// (SimpleRulesRanker, today's order).
class BrainHomeConfig {
  const BrainHomeConfig({this.homeRanker = 'off', this.userId, this.at});

  static const off = BrainHomeConfig();

  final String homeRanker;
  final String? userId;
  final DateTime? at;

  bool get on => homeRanker == 'on';

  Map<String, Object?> toJson() => {'home_ranker': homeRanker, 'uid': userId, 'at': at?.toUtc().toIso8601String()};

  static BrainHomeConfig? fromJson(Object? v) {
    if (v is! Map) return null;
    return BrainHomeConfig(
      homeRanker: '${v['home_ranker'] ?? 'off'}',
      userId: v['uid'] as String?,
      at: DateTime.tryParse('${v['at'] ?? ''}'),
    );
  }

  /// The server's answer; anything but {ok: true, enabled: true, home_ranker: "on"} = off.
  static BrainHomeConfig fromAnswer(Map<String, dynamic> r, String userId, DateTime now) => BrainHomeConfig(
    homeRanker: r['ok'] == true && r['enabled'] == true && r['home_ranker'] == 'on' ? 'on' : 'off',
    userId: userId,
    at: now,
  );
}

const brainHomeConfigKey = 'brain_home_config_v1';

BrainHomeConfig readBrainHomeConfig(SharedPreferences prefs, String? userId) {
  if (userId == null) return BrainHomeConfig.off;
  try {
    final c = BrainHomeConfig.fromJson(jsonDecode(prefs.getString(brainHomeConfigKey) ?? ''));
    return c == null || c.userId != userId ? BrainHomeConfig.off : c;
  } on FormatException {
    return BrainHomeConfig.off;
  }
}

class BrainHomeSwitch extends Notifier<BrainHomeConfig> {
  bool _asking = false;

  @override
  BrainHomeConfig build() {
    final uid = ref.watch(authControllerProvider.select((a) => a.signedIn ? a.userId : null));
    return readBrainHomeConfig(ref.read(sharedPrefsProvider), uid);
  }

  /// Asks the server when the copy is older than a day (or [force]); only
  /// while the brain is on. Failures keep the copy. Never throws.
  Future<BrainHomeConfig> refresh({bool force = false}) async {
    final auth = ref.read(authControllerProvider);
    final uid = auth.signedIn ? auth.userId : null;
    if (uid == null || _asking || !ref.read(brainEnabledProvider)) return state;
    final now = ref.read(brainClockProvider)();
    final at = state.at;
    if (!force && state.userId == uid && at != null && now.difference(at).abs() < brainConfigMaxAge) return state;
    final rpc = ref.read(brainRpcProvider);
    if (rpc == null) return state;
    _asking = true;
    try {
      final r = await rpc('brain_home_config').timeout(const Duration(seconds: 12));
      final c = BrainHomeConfig.fromAnswer(r, uid, now);
      await ref.read(sharedPrefsProvider).setString(brainHomeConfigKey, jsonEncode(c.toJson()));
      if (ref.mounted) state = c;
      return c;
    } catch (error) {
      // SQL 169 not run yet / offline: keep the copy (never asked = off)
      appLog.info('brain_home_config offline: $error');
      return state;
    } finally {
      _asking = false;
    }
  }
}

final brainHomeSwitchProvider = NotifierProvider<BrainHomeSwitch, BrainHomeConfig>(BrainHomeSwitch.new);

/// What today's plan tells the Home order (no network call).
BrainHomeSignals brainHomeSignalsOf(PlanCardState? st, {bool videos = false}) {
  if (st == null) return BrainHomeSignals(videos: videos);
  var due = 0;
  for (final b in st.plan.plan.blocks) {
    if (b.kind == 'review') due += b.due ?? 0;
  }
  final weak = st.plan.weak.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  final subjects = <FSubject>[];
  for (final e in weak) {
    final s = subjectForModule(e.key);
    if (!subjects.contains(s)) subjects.add(s);
  }
  return BrainHomeSignals(dueToday: st.doneToday ? 0 : due, weakSubjects: subjects, videos: videos);
}

/// The brain Home order, or null = SimpleRulesRanker (brain off, or
/// home_ranker not "on" for this account).
final brainShelfRankerProvider = Provider<ShelfRanker?>((ref) {
  if (!ref.watch(brainEnabledProvider) || !ref.watch(brainHomeSwitchProvider).on) return null;
  return BrainShelfRanker(brainHomeSignalsOf(ref.watch(brainPlanProvider).value, videos: planParams.videos));
});
