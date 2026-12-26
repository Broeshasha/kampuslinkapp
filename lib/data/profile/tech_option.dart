import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../content/content_v2_study.dart' show contentV2StudyListProvider;
import '../core_loop/daily5_progress.dart' show bacStreamProvider;
import '../prompts/prompts.dart' show PromptSession;
import '../providers.dart' show kampusApiProvider;
import '../reminders/exact_plan.dart' show algiersDayKey;
import '../sync/sync_controller.dart';

/// The technology options of the "technique mathématique" stream.
const techOptionCodes = ['civil', 'electrical', 'mechanical', 'process'];

/// The module of each option.
const techOptionModules = {'civil': 3016, 'electrical': 3017, 'mechanical': 3018, 'process': 3019};

/// What the server says (get_my_tech_option). The question is asked ONCE;
/// [option] can be changed later in the profile.
class TechOption {
  const TechOption({this.needed = false, this.option, this.options = const []});

  /// Not a TM student, the function is not on the server yet, or never asked.
  static const none = TechOption();

  final bool needed;
  final String? option;
  final List<String> options;

  /// Something to show in the profile.
  bool get known => options.isNotEmpty;

  static TechOption parse(Object? v) {
    if (v is! Map) return none;
    final raw = v['options'];
    final options = [
      if (raw is List)
        for (final o in raw)
          if (techOptionCodes.contains(o)) o as String,
    ];
    final option = v['option'];
    final mine = techOptionCodes.contains(option) ? option as String : null;
    if (options.isEmpty) return none;
    return TechOption(needed: v['needed'] == true && mine == null, option: mine, options: options);
  }

  Map<String, Object?> toJson() => {'needed': needed, 'option': option, 'options': options};
}

typedef TechOptionRpc = Future<Object?> Function(String name, Map<String, dynamic>? params);

/// null = no server here. Tests replace it.
final techOptionRpcProvider = Provider<TechOptionRpc?>((ref) {
  final api = ref.watch(kampusApiProvider);
  return api == null ? null : (name, params) => api.notifRpc(name, params);
});

/// Only a TM student is ever asked or shown anything.
final isTmStudentProvider = Provider<bool>((ref) => ref.watch(bacStreamProvider) == 'mtm');

class TechOptionController extends Notifier<TechOption> {
  static const _askedKey = 'tech_option_asked_day';
  DateTime? _readAt;

  String get _key => 'tech_option:${ref.read(authControllerProvider).userId ?? ''}';

  @override
  TechOption build() {
    final uid = ref.watch(authControllerProvider.select((a) => a.userId));
    _readAt = null;
    if (uid == null || !ref.watch(isTmStudentProvider)) return TechOption.none;
    try {
      return TechOption.parse(jsonDecode(ref.read(sharedPrefsProvider).getString(_key) ?? 'null'));
    } catch (_) {
      return TechOption.none;
    }
  }

  /// Study was opened: ask the server (at most every 10 minutes). Offline
  /// or no such function: what the phone knew stays.
  Future<void> refresh() async {
    final rpc = ref.read(techOptionRpcProvider);
    if (rpc == null || !ref.read(isTmStudentProvider)) return;
    final last = _readAt, now = DateTime.now();
    if (last != null && now.difference(last) < const Duration(minutes: 10)) return;
    final key = _key;
    try {
      final v = await rpc('get_my_tech_option', null);
      if (!ref.mounted || key != _key) return;
      _readAt = now;
      await _keep(TechOption.parse(v));
    } catch (e) {
      appLog.info('tech option: ${e.runtimeType}');
    }
  }

  Future<void> _keep(TechOption v) async {
    state = v;
    await ref.read(sharedPrefsProvider).setString(_key, jsonEncode(v.toJson()));
  }

  /// The sheet may open by itself: still needed, and not twice a day.
  bool get mayAsk =>
      state.needed &&
      ref.read(sharedPrefsProvider).getString(_askedKey) != algiersDayKey(DateTime.now()) &&
      !PromptSession.reviewOn(ref.read(sharedPrefsProvider), DateTime.now());

  Future<void> asked() => ref.read(sharedPrefsProvider).setString(_askedKey, algiersDayKey(DateTime.now()));

  /// Saves the choice, then reads the list of subjects again. false = not
  /// saved (offline...): nothing changes.
  Future<bool> choose(String option) async {
    final rpc = ref.read(techOptionRpcProvider);
    if (rpc == null || !state.options.contains(option)) return false;
    try {
      final r = await rpc('set_my_tech_option', {'p_option': option});
      if (r is! Map || r['ok'] != true) return false;
      if (!ref.mounted) return true;
      await _keep(TechOption(option: '${r['option'] ?? option}', options: state.options));
      ref.invalidate(contentV2StudyListProvider);
      unawaited(ref.read(syncControllerProvider.notifier).modulesChanged());
      return true;
    } catch (e) {
      appLog.info('tech option: ${e.runtimeType}');
      return false;
    }
  }
}

final techOptionProvider = NotifierProvider<TechOptionController, TechOption>(TechOptionController.new);
