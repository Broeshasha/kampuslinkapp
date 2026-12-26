import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/card_memory_pack.dart';
import '../../brain/fsrs.dart';
import '../../core/logging/logger.dart';
import 'brain_config.dart' show BrainRpc;
import 'brain_service.dart';

/// Brain V1 backup (SQL 161 brain_save / brain_get_my_state): the skill state
/// and the packed card memory of every CHANGED module, at most about twice a
/// day (and when the app goes to the background with changes). Each module
/// has a rev that only goes up; the server keeps a row only for a higher rev.
/// 'off' / 'not_in_module' / 'too_big' are handled quietly.

const brainBackupEvery = Duration(hours: 12);

/// Going to the background again and again (a message, a call) does not
/// rewrite the whole state each time: at most every 3 hours. What changed
/// stays marked on the phone and goes with a later backup.
const brainBackupPauseGap = Duration(hours: 3);
const brainBackupMaxItems = 40;
const brainBackupAtKey = 'brain_backup_at';
const brainBackupResultKey = 'brain_backup_result';
const brainRestoreResultKey = 'brain_restore_result';

class BrainBackupResult {
  const BrainBackupResult(this.status, {this.applied = 0, this.skipped = 0});

  /// off / too_soon / nothing / ok / server_(error) / error
  final String status;
  final int applied;
  final int skipped;

  @override
  String toString() => '$status (applied $applied, skipped $skipped)';
}

class BrainBackup {
  BrainBackup({
    required this.brain,
    required this.prefs,
    required this.rpc,
    this.build,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Brain brain;
  final SharedPreferences prefs;
  final BrainRpc? Function() rpc;
  final int? Function()? build;
  final DateTime Function() _now;
  bool _running = false;

  DateTime? get lastRun => DateTime.tryParse(prefs.getString(brainBackupAtKey) ?? '');

  Future<BrainBackupResult> _keep(BrainBackupResult r) async {
    await prefs.setString(brainBackupAtKey, _now().toUtc().toIso8601String());
    await prefs.setString(brainBackupResultKey, '$r');
    return r;
  }

  /// [force]: the app goes to the background (sent only if
  /// something changed, at most every [brainBackupPauseGap]).
  /// [leaving]: signing out wipes the phone, so what changed goes now.
  Future<BrainBackupResult> run({bool force = false, bool leaving = false}) async {
    if (!brain.on) return const BrainBackupResult('off');
    final call = rpc();
    if (call == null) return const BrainBackupResult('no_backend');
    final last = lastRun;
    if (!force && !leaving && last != null && _now().difference(last).abs() < brainBackupEvery) {
      return const BrainBackupResult('too_soon');
    }
    // after an error or a refusal the next pause tries again at once
    final lastOk = (prefs.getString(brainBackupResultKey) ?? '').startsWith('ok');
    if (force && !leaving && lastOk && last != null && _now().difference(last).abs() < brainBackupPauseGap) {
      return const BrainBackupResult('too_soon');
    }
    if (_running) return const BrainBackupResult('too_soon');
    final dirty = (await brain.dirtyModules()).where((m) => m > 0).toList()..sort();
    if (dirty.isEmpty) return const BrainBackupResult('nothing');
    _running = true;
    try {
      final items = <Map<String, Object?>>[];
      final revs = <int, int>{};
      final sent = <int>{};
      for (final m in dirty) {
        final r = await brain.rev(m) + 1;
        revs[m] = r;
        final skills = await brain.skillStateJson(m);
        if (skills != null) {
          sent.add(m);
          items.add({'kind': 'skill', 'module_id': m, 'rev': r, 'data': skills, 'build': ?build?.call()});
        }
        final cards = await brain.moduleCards(m);
        if (cards.isNotEmpty) {
          String? packed;
          try {
            packed = packCards(cards);
          } catch (error) {
            appLog.info('brain backup: module $m cards not packed: $error');
          }
          if (packed != null && packed.length <= maxPackedB64) {
            sent.add(m);
            items.add({
              'kind': 'cards',
              'module_id': m,
              'rev': r,
              'format': cardPackVersion,
              'cards': cards.length,
              'data': packed,
              'build': ?build?.call(),
            });
          }
        }
      }
      // the rev goes up BEFORE the call: a lost answer never reuses a rev
      for (final e in revs.entries) {
        await brain.setRev(e.key, e.value);
      }
      var applied = 0, skipped = 0;
      final done = <int>{};
      final failed = <int>{};
      for (var i = 0; i < items.length; i += brainBackupMaxItems) {
        final part = items.sublist(i, i + brainBackupMaxItems > items.length ? items.length : i + brainBackupMaxItems);
        final answer = await call('brain_save', {'p_items': part});
        if (answer['ok'] != true) {
          final err = '${answer['error'] ?? 'refused'}';
          return await _keep(BrainBackupResult('server_$err', applied: applied, skipped: skipped));
        }
        for (final r in (answer['results'] as List?) ?? const []) {
          if (r is! Map) continue;
          final m = (r['module_id'] as num?)?.toInt();
          final status = '${r['status']}';
          if (status == 'applied') {
            applied++;
          } else {
            skipped++; // kept (server had a higher rev), not_in_module, too_big, invalid
          }
          if (m == null) continue;
          // server trouble words are retried next time; the rest is final
          final why = '${r['why'] ?? ''}';
          if (status == 'rejected' && !const {'not_in_module', 'too_big', 'invalid', 'unknown_kind'}.contains(why)) {
            failed.add(m);
          } else {
            done.add(m);
          }
        }
      }
      for (final m in dirty) {
        // nothing to send (or too big to pack) counts as done too
        if (!failed.contains(m) && (done.contains(m) || !sent.contains(m))) await brain.clearDirty(m);
      }
      return await _keep(BrainBackupResult('ok', applied: applied, skipped: skipped));
    } catch (error) {
      appLog.info('brain backup: $error');
      return await _keep(const BrainBackupResult('error'));
    } finally {
      _running = false;
    }
  }

  /// Once per phone (fresh install, or the first time the brain is on):
  /// brings back what the server keeps. A module's skills are taken only
  /// when this phone has none for it; cards are merged (newest review wins).
  /// The local rev becomes at least the server's. Offline: tried again later.
  Future<String> restoreOnce() async {
    if (!brain.on) return 'off';
    if (await brain.flag(brainRestoredKey)) return 'done_before';
    final call = rpc();
    if (call == null) return 'no_backend';
    try {
      final answer = await call('brain_get_my_state', {'p_module': null});
      if (answer['ok'] != true) return 'server_${answer['error'] ?? 'refused'}';
      var skills = 0, cards = 0;
      for (final row in (answer['skills'] as List?) ?? const []) {
        if (row is! Map) continue;
        final m = (row['module_id'] as num?)?.toInt();
        final data = row['data'];
        if (m == null || data is! Map) continue;
        if ((await brain.skillStates(m)).isEmpty) {
          try {
            await brain.putSkillStateJson(m, data.cast<String, dynamic>());
            skills++;
          } on FormatException {
            // another version: the phone keeps its own (empty) state
          }
        }
        await _raiseRev(m, row['rev']);
      }
      for (final row in (answer['cards'] as List?) ?? const []) {
        if (row is! Map) continue;
        final m = (row['module_id'] as num?)?.toInt();
        if (m == null) continue;
        if ((row['format'] as num?)?.toInt() == cardPackVersion && row['data'] is String) {
          List<FsrsCard> list;
          try {
            list = unpackCards(row['data'] as String);
          } catch (_) {
            list = const [];
          }
          cards += await brain.mergeCards(m, list);
        }
        await _raiseRev(m, row['rev']);
      }
      final result = 'ok: $skills skill modules, $cards cards';
      await brain.setFlag(brainRestoredKey, '${_now().toUtc().toIso8601String()} $result');
      await prefs.setString(brainRestoreResultKey, result);
      return result;
    } catch (error) {
      appLog.info('brain restore: $error');
      await prefs.setString(brainRestoreResultKey, 'error (will retry)');
      return 'error';
    }
  }

  Future<void> _raiseRev(int m, Object? rev) async {
    final r = rev is num ? rev.toInt() : 0;
    if (r > await brain.rev(m)) await brain.setRev(m, r);
  }
}
