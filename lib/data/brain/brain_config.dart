import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/box_migration.dart' show brainDayOf;
import '../../core/auth/auth_controller.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../providers.dart' show kampusApiProvider;

/// Brain V1 server switch (SQL 161 brain_config): asked at most once a day,
/// kept in prefs per account. Signed out, or never asked and offline = OFF.
/// While off the app behaves exactly as before (Leitner boxes, no brain
/// writes, no brain calls other than this daily check).

/// The bac day for the brain (spec 3.2, 10.6): the brain's own bac_date
/// (brain_config(), SQL 164) when set, else app_config.bac_date (the same
/// founder setting as the "about N weeks" line), as a brain day; [estimate] =
/// its bac_date_confirmed is not true. day null = no date (no bac cap, no bac
/// line).
({int? day, bool estimate}) brainBacDayOf(Map<String, dynamic> config, [BrainConfig? brain]) {
  final c = brainBacConfig(config, brain);
  final at = DateTime.tryParse('${c['bac_date'] ?? ''}');
  return (day: at == null ? null : brainDayOf(at), estimate: c['bac_date_confirmed'] != true);
}

/// app_config with the brain's own bac settings on top (spec 18.0, SQL 164):
/// brain_config's bac_subjects (official coefficients) when set, else
/// app_config's; brain_config's bac_date (with its bac_date_confirmed) when
/// set, else app_config's. app_config itself is never written for the brain.
Map<String, dynamic> brainBacConfig(Map<String, dynamic> config, BrainConfig? brain) {
  if (brain == null || (brain.bacSubjects == null && brain.bacDate == null)) return config;
  return {
    ...config,
    if (brain.bacSubjects != null) 'bac_subjects': brain.bacSubjects,
    if (brain.bacDate != null) 'bac_date': brain.bacDate,
    if (brain.bacDate != null) 'bac_date_confirmed': brain.bacDateConfirmed == true,
  };
}

/// One answer of brain_config() (+ when it was asked, for which account).
class BrainConfig {
  const BrainConfig({
    this.enabled = false,
    this.mode = 'off',
    this.userId,
    this.at,
    this.error,
    this.bacSubjects,
    this.bacDate,
    this.bacDateConfirmed,
  });

  static const off = BrainConfig();

  /// The brain's own bac settings (brain_settings via brain_config(), SQL 164).
  /// null = not set there (the app then uses app_config).
  final Map<String, dynamic>? bacSubjects;
  final String? bacDate;
  final bool? bacDateConfirmed;

  final bool enabled;
  final String mode;
  final String? userId;
  final DateTime? at;

  /// Why the last check failed (null = it answered).
  final String? error;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'mode': mode,
    'uid': userId,
    'at': at?.toUtc().toIso8601String(),
    if (bacSubjects != null) 'bac_subjects': bacSubjects,
    if (bacDate != null) 'bac_date': bacDate,
    if (bacDateConfirmed != null) 'bac_date_confirmed': bacDateConfirmed,
  };

  /// A cached copy (older copies without the bac keys still load: null).
  static BrainConfig? fromJson(Object? v) {
    if (v is! Map) return null;
    return BrainConfig(
      enabled: v['enabled'] == true,
      mode: '${v['mode'] ?? 'off'}',
      userId: v['uid'] as String?,
      at: DateTime.tryParse('${v['at'] ?? ''}'),
      bacSubjects: _subjectsOf(v['bac_subjects']),
      bacDate: _dateOf(v['bac_date']),
      bacDateConfirmed: v['bac_date_confirmed'] is bool ? v['bac_date_confirmed'] as bool : null,
    );
  }

  /// The server's answer {ok, enabled, mode, bac_subjects?, bac_date?,
  /// bac_date_confirmed?} -> a config (anything else = off; missing bac keys = null).
  static BrainConfig fromAnswer(Map<String, dynamic> r, String userId, DateTime now) => BrainConfig(
    enabled: r['ok'] == true && r['enabled'] == true,
    mode: '${r['mode'] ?? 'off'}',
    userId: userId,
    at: now,
    bacSubjects: _subjectsOf(r['bac_subjects']),
    bacDate: _dateOf(r['bac_date']),
    bacDateConfirmed: r['bac_date_confirmed'] is bool ? r['bac_date_confirmed'] as bool : null,
  );

  BrainConfig withError(String error) => BrainConfig(
    enabled: enabled,
    mode: mode,
    userId: userId,
    at: at,
    error: error,
    bacSubjects: bacSubjects,
    bacDate: bacDate,
    bacDateConfirmed: bacDateConfirmed,
  );

  static Map<String, dynamic>? _subjectsOf(Object? v) => v is Map && v.isNotEmpty ? Map<String, dynamic>.from(v) : null;

  /// A date the app can read, else null.
  static String? _dateOf(Object? v) {
    final s = v is String ? v.trim() : '';
    return s.isNotEmpty && DateTime.tryParse(s) != null ? s : null;
  }
}

const brainConfigKey = 'brain_config_v1';
const brainDevForceKey = 'brain_dev_force_on';
const brainConfigMaxAge = Duration(days: 1);

typedef BrainRpc = Future<Map<String, dynamic>> Function(String name, [Map<String, dynamic>? params]);

/// The rpc used by the brain (null = no backend: tests, no .env).
final brainRpcProvider = Provider<BrainRpc?>((ref) {
  final api = ref.watch(kampusApiProvider);
  return api?.notifRpc;
});

BrainConfig readBrainConfig(SharedPreferences prefs, String? userId) {
  if (userId == null) return BrainConfig.off;
  try {
    final c = BrainConfig.fromJson(jsonDecode(prefs.getString(brainConfigKey) ?? ''));
    if (c == null || c.userId != userId) return BrainConfig.off;
    return c;
  } on FormatException {
    return BrainConfig.off;
  }
}

/// The cached switch of the signed-in account; [refresh] asks the server
/// when the copy is older than a day (or [force]). Failures keep the copy.
class BrainSwitch extends Notifier<BrainConfig> {
  bool _asking = false;

  /// A failed check is not asked again for 30 minutes (this app run).
  DateTime? _failedAt;

  @override
  BrainConfig build() {
    final uid = ref.watch(authControllerProvider.select((a) => a.signedIn ? a.userId : null));
    return readBrainConfig(ref.read(sharedPrefsProvider), uid);
  }

  DateTime Function() get _now => ref.read(brainClockProvider);

  bool get stale {
    final at = state.at;
    return at == null || _now().difference(at).abs() >= brainConfigMaxAge;
  }

  Future<BrainConfig> refresh({bool force = false}) async {
    final auth = ref.read(authControllerProvider);
    final uid = auth.signedIn ? auth.userId : null;
    if (uid == null || _asking || (!force && !stale && state.userId == uid)) return state;
    final failed = _failedAt;
    if (!force && failed != null && _now().difference(failed).abs() < const Duration(minutes: 30)) return state;
    final rpc = ref.read(brainRpcProvider);
    if (rpc == null) return state;
    _asking = true;
    try {
      final r = await rpc('brain_config').timeout(const Duration(seconds: 12));
      final c = BrainConfig.fromAnswer(r, uid, _now());
      await ref.read(sharedPrefsProvider).setString(brainConfigKey, jsonEncode(c.toJson()));
      if (ref.mounted) state = c;
      return c;
    } catch (error) {
      appLog.info('brain_config offline: $error');
      _failedAt = _now();
      if (ref.mounted && state.userId == uid) {
        state = state.withError('$error');
      }
      return state;
    } finally {
      _asking = false;
    }
  }
}

final brainSwitchProvider = NotifierProvider<BrainSwitch, BrainConfig>(BrainSwitch.new);

/// The brain's clock (tests replace it).
final brainClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Debug builds only: force the brain on with the inspector's dev switch.
class BrainDevForce extends Notifier<bool> {
  @override
  bool build() => kDebugMode && (ref.read(sharedPrefsProvider).getBool(brainDevForceKey) ?? false);

  Future<void> set(bool on) async {
    if (!kDebugMode) return;
    await ref.read(sharedPrefsProvider).setBool(brainDevForceKey, on);
    state = on;
  }
}

final brainDevForceProvider = NotifierProvider<BrainDevForce, bool>(BrainDevForce.new);

/// THE switch: signed in AND (server says on for this account OR debug dev
/// switch). Everything of the brain checks it.
final brainEnabledProvider = Provider<bool>((ref) {
  if (!ref.watch(isSignedInProvider)) return false;
  return ref.watch(brainDevForceProvider) || ref.watch(brainSwitchProvider).enabled;
});

/// kl-brain base address: --dart-define KL_BRAIN_URL first, then .env
/// (same pattern as SUPABASE_URL). Empty = nothing is uploaded, events wait.
const _brainUrlDefine = String.fromEnvironment('KL_BRAIN_URL');

String brainBaseUrl() {
  if (_brainUrlDefine.isNotEmpty) return _brainUrlDefine;
  try {
    return (dotenv.maybeGet('KL_BRAIN_URL') ?? '').trim();
  } catch (_) {
    return ''; // .env not loaded (tests, web)
  }
}

final brainUrlProvider = Provider<String>((ref) => brainBaseUrl());
