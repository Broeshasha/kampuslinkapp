import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/logger.dart';
import '../db/app_database.dart';
import 'brain_service.dart';

/// Brain V1 event upload (design 3.1): ndjson batches to
/// `${KL_BRAIN_URL}/v1/events` with the Supabase access token as Bearer.
/// At most every 30 minutes (and when the app goes to the background), never
/// while the switch is off, never without an address or a token. A failed
/// batch stays on the phone for the next run (offline = events wait).
/// The kl-brain Worker takes at most 500 lines / 256 KB per request and
/// answers {ok, accepted}.

const brainUploadEvery = Duration(minutes: 30);
const brainMaxLines = 500;
const brainMaxBytes = 256 * 1024;

/// Batches per run (500 events each): a long offline week goes out in a few
/// runs, never in one burst.
const brainMaxBatchesPerRun = 4;

const brainUploadAtKey = 'brain_upload_at';

/// A random id of this install (never the account): the first part of `eid`.
const brainInstallKey = 'brain:install';

String brainInstallId(SharedPreferences prefs) {
  final have = prefs.getString(brainInstallKey);
  if (have != null && have.isNotEmpty) return have;
  final r = Random.secure();
  final id = List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  unawaited(prefs.setString(brainInstallKey, id));
  return id;
}

/// Free storage (bytes) for [Brain.prune]; null = unknown (keep everything).
typedef FreeBytes = Future<int?> Function();
const brainUploadResultKey = 'brain_upload_result';

typedef BrainPost = Future<http.Response> Function(Uri url, Map<String, String> headers, String body);

Future<http.Response> defaultBrainPost(Uri url, Map<String, String> headers, String body) =>
    http.post(url, headers: headers, body: body).timeout(const Duration(seconds: 20));

/// One event as one ndjson line, in the fields kl-brain's cleanEvent keeps
/// (no user id, no name: the Worker knows the account from the token and
/// stores it under an anonymous id). kl-brain skips a line without an item
/// or a module (e.g. Night Battle answers: no question id, no module).
///
/// `eid` (polish 4): `<install>.<row id>`, the same on every retry of the same
/// event, so the server can drop a batch it already stored (its reply was
/// lost). kl-brain ignores it until the server part is done
/// (PROPOSALS_SERVER_21DEC.md).
Map<String, Object?> brainEventLine(BrainEventRow e, {String? install}) => {
  'eid': ?(install == null ? null : '$install.${e.id}'),
  'kind': e.kind,
  'item': ?(e.itemId ?? e.ref),
  'ref': ?e.ref,
  'module_id': ?e.moduleId,
  'skill_id': ?e.skillId,
  'difficulty': ?e.difficulty,
  'time_ms': ?e.timeMs,
  'correct': ?e.correct,
  'hint_used': e.hintUsed,
  'offline': e.offline,
  'source': e.source,
  'at': DateTime.fromMillisecondsSinceEpoch(e.atMs, isUtc: true).toIso8601String(),
  'tz': e.tzMin,
};

/// Splits [events] into request bodies: at most [maxLines] lines and
/// [maxBytes] bytes each. Returns (body, ids) pairs, in order.
List<({String body, List<int> ids})> brainBatches(
  List<BrainEventRow> events, {
  int maxLines = brainMaxLines,
  int maxBytes = brainMaxBytes,
  String? install,
}) {
  final out = <({String body, List<int> ids})>[];
  var buf = StringBuffer();
  var ids = <int>[];
  var bytes = 0;
  for (final e in events) {
    final line = '${jsonEncode(brainEventLine(e, install: install))}\n';
    final n = utf8.encode(line).length;
    if (ids.isNotEmpty && (ids.length >= maxLines || bytes + n > maxBytes)) {
      out.add((body: buf.toString(), ids: ids));
      buf = StringBuffer();
      ids = <int>[];
      bytes = 0;
    }
    buf.write(line);
    ids.add(e.id);
    bytes += n;
  }
  if (ids.isNotEmpty) out.add((body: buf.toString(), ids: ids));
  return out;
}

/// The result of one run (also kept in prefs for the inspector).
class BrainUploadResult {
  const BrainUploadResult(this.status, {this.sent = 0, this.at});

  /// off / no_url / no_token / too_soon / nothing / ok / http_<code> / error
  final String status;
  final int sent;
  final DateTime? at;

  @override
  String toString() => '$status (sent $sent)';
}

class BrainUploader {
  BrainUploader({
    required this.brain,
    required this.prefs,
    required this.baseUrl,
    required this.token,
    this.freshToken,
    BrainPost? post,
    DateTime Function()? now,
    this.freeBytes,
  }) : _post = post ?? defaultBrainPost,
       _now = now ?? DateTime.now;

  /// Free storage, read before pruning (unsent events go only when < 200 MB).
  final FreeBytes? freeBytes;

  final Brain brain;
  final SharedPreferences prefs;
  final String Function() baseUrl;
  final String? Function() token;

  /// A refreshed login token after a 401 (expired token); asked once a run.
  final Future<String?> Function()? freshToken;
  final BrainPost _post;
  final DateTime Function() _now;
  bool _running = false;

  DateTime? get lastRun => DateTime.tryParse(prefs.getString(brainUploadAtKey) ?? '');

  Future<BrainUploadResult> _keep(BrainUploadResult r) async {
    await prefs.setString(brainUploadAtKey, _now().toUtc().toIso8601String());
    await prefs.setString(brainUploadResultKey, '${r.status} ${r.sent}');
    return r;
  }

  /// [force]: the app went to the background (no 30-minute wait).
  Future<BrainUploadResult> run({bool force = false}) async {
    if (!brain.on) return const BrainUploadResult('off');
    final base = baseUrl().trim();
    if (base.isEmpty) return const BrainUploadResult('no_url');
    final last = lastRun;
    if (!force && last != null && _now().difference(last).abs() < brainUploadEvery) {
      return const BrainUploadResult('too_soon');
    }
    if (_running) return const BrainUploadResult('too_soon');
    var t = token();
    if (t == null || t.isEmpty) return const BrainUploadResult('no_token');
    var refreshed = false;
    _running = true;
    var sent = 0;
    try {
      final url = Uri.parse('${base.endsWith('/') ? base.substring(0, base.length - 1) : base}/v1/events');
      for (var round = 0; round < brainMaxBatchesPerRun; round++) {
        final events = await brain.unsent(limit: brainMaxLines);
        if (events.isEmpty) break;
        for (final b in brainBatches(events, install: brainInstallId(prefs))) {
          Future<http.Response> send() => _post(url, {
            'authorization': 'Bearer $t',
            'content-type': 'application/x-ndjson',
          }, b.body);
          var r = await send();
          final fresh = freshToken;
          if (r.statusCode == 401 && !refreshed && fresh != null) {
            refreshed = true;
            final t2 = await fresh();
            if (t2 != null && t2.isNotEmpty) {
              t = t2;
              r = await send();
            }
          }
          if (r.statusCode != 200) {
            return await _keep(BrainUploadResult('http_${r.statusCode}', sent: sent));
          }
          final answer = jsonDecode(r.body);
          if (answer is! Map || answer['ok'] != true) {
            return await _keep(BrainUploadResult('refused', sent: sent));
          }
          await brain.markUploaded(b.ids);
          sent += b.ids.length;
        }
        if (events.length < brainMaxLines) break;
      }
      int? free;
      try {
        free = await freeBytes?.call();
      } catch (_) {}
      await brain.prune(freeBytes: free);
      return await _keep(BrainUploadResult(sent == 0 ? 'nothing' : 'ok', sent: sent, at: _now()));
    } catch (error) {
      appLog.info('brain upload: $error');
      return await _keep(BrainUploadResult('error', sent: sent));
    } finally {
      _running = false;
    }
  }
}
