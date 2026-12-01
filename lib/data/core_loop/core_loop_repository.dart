import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../ui/fhemt/core/core_loop.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import '../providers.dart';
import '../sync/outbox_repository.dart';

typedef CdnFetch = Future<Uint8List> Function(Uri url);

/// The core loop's data: the first match (1.5.0) and, later, «تحدي اليوم».
/// Questions come from the CDN (written by tools/daily5/pick_daily5.py);
/// results go through the normal outbox (offline first, synced later).
class CoreLoopRepository {
  CoreLoopRepository({
    required this.fetch,
    required this.outbox,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CdnFetch fetch;
  final OutboxRepository outbox;
  final DateTime Function() _now;

  static const timeout = Duration(seconds: 12);

  /// Today in Algiers (UTC+1, no summer time).
  String algiersDay() {
    final d = _now().toUtc().add(const Duration(hours: 1));
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  Future<List<GameQuestion>?> _questions(String path, String lang) async {
    try {
      final bytes = await fetch(Uri.parse('$cdnBaseUrl$path')).timeout(timeout);
      final doc = jsonDecode(utf8.decode(bytes));
      if (doc is! Map<String, dynamic>) return null;
      final qs = daily5FromJson(doc, lang);
      return qs.length >= 3 ? qs : null;
    } catch (_) {
      return null;
    }
  }

  /// The first match of [stream] ('se', 'm'): `v1/starter/<stream>.json`, else
  /// today's «تحدي اليوم» file. null = nothing reachable (the student goes
  /// straight to Home; never a dead end).
  Future<List<GameQuestion>?> loadFirstMatch(String stream, String lang) async =>
      await _questions('v1/starter/$stream.json', lang) ??
      await _questions('v1/daily5/$stream/${algiersDay()}.json', lang);

  /// One normal "answer" op per quiz question the student answered (the
  /// source's option index: options were shuffled in the file). Cards and
  /// sets have no server question: nothing to send for them.
  Future<void> recordAnswers(
    List<GameQuestion> questions,
    List<int> answers,
  ) async {
    final at = _now().toUtc().toIso8601String();
    for (var i = 0; i < questions.length && i < answers.length; i++) {
      final q = questions[i];
      final order = q.optionOrder;
      final a = answers[i];
      if (q.questionId == null || order == null || a < 0 || a >= order.length) {
        continue;
      }
      await outbox.enqueue('answer', {
        'question_id': q.questionId,
        'choice': order[a],
        'at': at,
      });
    }
  }

  /// SQL 87: one row per student ever, +30 XP once.
  Future<void> recordFirstMatch({
    required String stream,
    required int score,
    required int botScore,
    required int seconds,
  }) => outbox.enqueue('first_match_done', {
    'stream': stream,
    'score': score.clamp(0, 5),
    'bot_score': botScore.clamp(0, 5),
    'seconds': seconds.clamp(0, 3600),
    'at': _now().toUtc().toIso8601String(),
  });
}

Future<Uint8List> _get(http.Client client, Uri url) async {
  final r = await client.get(url);
  if (r.statusCode != 200) throw http.ClientException('${r.statusCode}', url);
  return r.bodyBytes;
}

final coreLoopRepositoryProvider = Provider<CoreLoopRepository>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return CoreLoopRepository(
    fetch: (url) => _get(client, url),
    outbox: ref.watch(outboxRepositoryProvider),
  );
});
