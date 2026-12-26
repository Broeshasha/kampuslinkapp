import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/logging/logger.dart';
import '../db/app_database.dart';
import '../reminders/exact_plan.dart' show algiersDayKey;

const _backoff = [
  Duration(seconds: 5),
  Duration(seconds: 30),
  Duration(minutes: 2),
  Duration(minutes: 10),
];

/// MASTER_PLAN 7.5: 5 s, 30 s, 2 min, 10 min, then every 15 min.
Duration outboxBackoff(int attempts) {
  if (attempts <= 0) return Duration.zero;
  if (attempts <= _backoff.length) return _backoff[attempts - 1];
  return const Duration(minutes: 15);
}

/// After this many failed server answers an op is "set aside" (polish 4):
/// it stays in the queue and is still retried at its own time, but newer ops
/// no longer wait behind it. Never deleted, never lost.
const outboxAsideAfter = 6;

/// The phone-side queue of writes. An op is only deleted when the server
/// answered applied / duplicate / rejected. Network errors keep it.
class OutboxRepository {
  OutboxRepository(this._db, {DateTime Function()? now, Uuid? uuid})
    : _now = now ?? DateTime.now,
      _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final DateTime Function() _now;
  final Uuid _uuid;
  int _lastSeq = 0;

  int _nextSeq() {
    final t = _now().microsecondsSinceEpoch;
    _lastSeq = t > _lastSeq ? t : _lastSeq + 1;
    return _lastSeq;
  }

  /// [replaceKey]: keep only the newest op with this key (reading_position).
  Future<String> enqueue(
    String kind,
    Map<String, Object?> payload, {
    String? replaceKey,
  }) async {
    final opId = _uuid.v4();
    final now = _now();
    if (replaceKey != null) {
      await (_db.delete(
        _db.outbox,
      )..where((t) => t.replaceKey.equals(replaceKey))).go();
    }
    await _db
        .into(_db.outbox)
        .insert(
          OutboxCompanion(
            opId: Value(opId),
            seq: Value(_nextSeq()),
            kind: Value(kind),
            payloadJson: Value(jsonEncode(payload)),
            replaceKey: Value(replaceKey),
            createdAt: Value(now),
            nextAttemptAt: Value(now),
          ),
        );
    return opId;
  }

  /// Study minutes of one day grow ONE waiting op instead of a new one per
  /// page (max [studyOpMax] s each, the server's limit). Only an op that was
  /// never sent grows: [take] closes it first, so a resend can neither lose
  /// nor double count seconds.
  Future<void> addStudySeconds(int seconds) => _db.transaction(() async {
    final at = _now();
    final open = await (_db.select(
      _db.outbox,
    )..where((t) => t.replaceKey.equals(_studyOpen))).getSingleOrNull();
    if (open != null) {
      final old = jsonDecode(open.payloadJson) as Map<String, dynamic>;
      final sum = (old['seconds'] as num).toInt() + seconds;
      final sameDay =
          algiersDayKey(DateTime.parse('${old['at']}')) == algiersDayKey(at);
      final row = _db.update(_db.outbox)
        ..where((t) => t.opId.equals(open.opId));
      if (sameDay && sum <= studyOpMax) {
        await row.write(
          OutboxCompanion(
            payloadJson: Value(
              jsonEncode({'seconds': sum, 'at': at.toUtc().toIso8601String()}),
            ),
          ),
        );
        return;
      }
      await row.write(const OutboxCompanion(replaceKey: Value(null)));
    }
    await enqueue('study_time', {
      'seconds': seconds,
      // B09: the day travels too.
      'at': at.toUtc().toIso8601String(),
    }, replaceKey: _studyOpen);
  });

  static const studyOpMax = 900;
  static const _studyOpen = 'study_time:open';

  /// [due] for sending: what is returned here never changes any more.
  Future<List<OutboxRow>> take({int limit = 200}) => _db.transaction(() async {
    final rows = await due(limit: limit);
    if (rows.any((r) => r.replaceKey == _studyOpen)) {
      await (_db.update(_db.outbox)
            ..where((t) => t.replaceKey.equals(_studyOpen)))
          .write(const OutboxCompanion(replaceKey: Value(null)));
    }
    return rows;
  });

  /// Ops ready to send now, oldest first. B09: STRICT order - an op that is
  /// still waiting holds back every newer op (a review never overtakes the
  /// answer before it).
  Future<List<OutboxRow>> due({int limit = 200}) async {
    final now = _now();
    final rows =
        await (_db.select(_db.outbox)
              ..orderBy([(t) => OrderingTerm.asc(t.seq)])
              ..limit(limit))
            .get();
    final out = <OutboxRow>[];
    for (final r in rows) {
      if (r.nextAttemptAt.isAfter(now)) {
        // a stuck op (set aside) does not hold back the newer ones
        if (r.attempts >= outboxAsideAfter) continue;
        break;
      }
      out.add(r);
    }
    return out;
  }

  /// B09: network back, sign-in, pull-to-refresh: try everything now.
  Future<void> resetBackoff() =>
      (_db.update(_db.outbox))
          .write(OutboxCompanion(nextAttemptAt: Value(_now())));

  Stream<int> watchPendingCount() {
    final count = countAll();
    final query = _db.selectOnly(_db.outbox)..addColumns([count]);
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  /// Applies sync_progress results; returns the sent ids with no answer.
  Future<Set<String>> applyResults(
    List<String> sentIds,
    List<dynamic> results,
  ) async {
    final answered = <String>{};
    await _db.transaction(() async {
      for (final r in results) {
        if (r is! Map) continue;
        final id = r['op_id']?.toString();
        final status = r['status']?.toString();
        if (id == null) continue;
        if (status != 'applied' &&
            status != 'duplicate' &&
            status != 'rejected') {
          continue;
        }
        if (status == 'rejected') {
          appLog.warn('outbox op $id rejected: ${r['message']}');
        }
        answered.add(id);
        await (_db.delete(_db.outbox)..where((t) => t.opId.equals(id))).go();
      }
    });
    return sentIds.toSet().difference(answered);
  }

  /// Network/server failure: keep the ops, wait longer before the next try.
  /// B09: [countAttempt] false (phone offline) = a short fixed pause, the
  /// growing back-off is for server trouble only.
  Future<void> markFailed(
    Iterable<String> opIds,
    String error, {
    bool countAttempt = true,
  }) async {
    final now = _now();
    await _db.transaction(() async {
      for (final id in opIds) {
        final row = await (_db.select(
          _db.outbox,
        )..where((t) => t.opId.equals(id))).getSingleOrNull();
        if (row == null) continue;
        final attempts = countAttempt ? row.attempts + 1 : row.attempts;
        if (countAttempt && attempts == outboxAsideAfter) {
          appLog.warn('outbox: ${row.kind} set aside after $attempts tries ($error); kept, retried later');
        }
        final wait = countAttempt
            ? outboxBackoff(attempts)
            : const Duration(seconds: 5);
        await (_db.update(_db.outbox)..where((t) => t.opId.equals(id))).write(
          OutboxCompanion(
            attempts: Value(attempts),
            nextAttemptAt: Value(now.add(wait)),
            lastError: Value(error),
          ),
        );
      }
    });
  }
}
