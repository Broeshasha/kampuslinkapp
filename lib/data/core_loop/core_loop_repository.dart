import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/core/core_loop.dart';
import '../brain/brain_providers.dart' show brainProvider;
import '../brain/brain_service.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import '../providers.dart';
import '../sync/outbox_repository.dart';
import '../../core/connectivity/net_health.dart';

typedef CdnFetch = Future<Uint8List> Function(Uri url);

/// A small offline copy of CDN files (a few KB each), by CDN path.
abstract class CoreLoopCache {
  String? read(String path);
  Future<void> write(String path, String json);
}

class PrefsCoreLoopCache implements CoreLoopCache {
  PrefsCoreLoopCache(this.prefs);
  final SharedPreferences prefs;
  static const _prefix = 'core_loop_cache:';

  @override
  String? read(String path) => prefs.getString('$_prefix$path');

  @override
  Future<void> write(String path, String json) =>
      prefs.setString('$_prefix$path', json);

  /// Drops the copies of past days (one Daily 5 file per day was kept
  /// forever). Android rewrites the WHOLE settings file on every save and
  /// waits for it when the app goes to the background: a settings file
  /// that only grows is a classic "app not responding" on slow phones.
  /// Returns how many copies were dropped.
  static Future<int> prune(SharedPreferences prefs, DateTime now) async {
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = RegExp(r'/(\d{4})-(\d{2})-(\d{2})\.json$');
    var dropped = 0;
    for (final k in prefs.getKeys().toList()) {
      if (!k.startsWith('${_prefix}v1/daily5/')) continue;
      final m = day.firstMatch(k);
      if (m == null) continue;
      final d = DateTime.utc(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
      if (today.difference(d).inDays > 2) {
        await prefs.remove(k);
        dropped++;
      }
    }
    return dropped;
  }
}

/// The core loop's data: the first match (1.5.0) and, later, «تحدي اليوم».
/// Questions come from the CDN (written by tools/daily5/pick_daily5.py);
/// results go through the normal outbox (offline first, synced later).
class CoreLoopRepository {
  CoreLoopRepository({
    required this.fetch,
    required this.outbox,
    this.cache,
    this.brain,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CdnFetch fetch;
  final OutboxRepository outbox;
  final CoreLoopCache? cache;

  /// Brain V1 (no-op while its switch is off).
  final Brain? brain;
  final DateTime Function() _now;

  static const timeout = Duration(seconds: 12);

  /// Today in Algiers (UTC+1, no summer time).
  String algiersDay() {
    final d = _now().toUtc().add(const Duration(hours: 1));
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// The file at [path]: the CDN first (a good copy is kept on the phone),
  /// else the copy on the phone (offline). null = neither.
  /// polish 9: a file fetched less than [fresh] ago is taken from the phone
  /// (Daily 5 opened twice, Home + the game: one download, not two).
  static const fresh = Duration(minutes: 5);
  static final Map<String, DateTime> _fetchedAt = {};

  Future<String?> _file(String path) async {
    final at = _fetchedAt[path];
    if (at != null && _now().difference(at).abs() < fresh) {
      final saved = cache?.read(path);
      if (saved != null) return saved;
    }
    try {
      final bytes = await fetch(Uri.parse('$cdnBaseUrl$path')).timeout(timeout);
      final text = utf8.decode(bytes);
      if (_parse(text, 'ar') != null) {
        await cache?.write(path, text);
        _fetchedAt[path] = _now();
      }
      return text;
    } catch (_) {
      return cache?.read(path);
    }
  }

  static List<GameQuestion>? _parse(String text, String lang) {
    try {
      final doc = jsonDecode(text);
      if (doc is! Map<String, dynamic>) return null;
      final qs = daily5FromJson(doc, lang);
      return qs.length >= 3 ? qs : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<GameQuestion>?> _questions(String path, String lang) async {
    final text = await _file(path);
    return text == null ? null : _parse(text, lang);
  }

  /// Onboarding opens (online, just signed in): keep the first match files
  /// on the phone so the match works even if the network drops after.
  Future<void> prefetchFirstMatch(Iterable<String> streams) async {
    for (final s in streams) {
      await _file('v1/starter/$s.json');
    }
  }

  /// The first match of [stream] ('se', 'm'): `v1/starter/<stream>.json`, else
  /// today's «تحدي اليوم» file. null = nothing reachable (the student goes
  /// straight to Home; never a dead end).
  Future<List<GameQuestion>?> loadFirstMatch(
    String stream,
    String lang,
  ) async =>
      await _questions('v1/starter/$stream.json', lang) ??
      await _questions('v1/daily5/$stream/${algiersDay()}.json', lang);

  /// Today's «تحدي اليوم» of [stream]; works offline once fetched (the
  /// week ahead is kept by [prefetchDaily5Ahead]).
  Future<List<GameQuestion>?> loadDaily5(String stream, String lang) =>
      _questions('v1/daily5/$stream/${algiersDay()}.json', lang);

  /// The next 7 days (a few KB each) so tomorrow's set is ready offline.
  /// A day not published yet is simply skipped.
  Future<void> prefetchDaily5Ahead(String stream, {int days = 7}) async {
    final base = _now().toUtc().add(const Duration(hours: 1));
    for (var i = 0; i < days; i++) {
      final d = base.add(Duration(days: i));
      final day =
          '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      final path = 'v1/daily5/$stream/$day.json';
      if (cache?.read(path) != null) continue;
      await _file(path);
    }
  }

  /// SQL 75/79: one per day; the server gives +50 XP and the streak day on
  /// the first finish, and the surprise freeze on the 3rd of a week.
  Future<void> recordDaily5Done({
    required String stream,
    required int score,
    required int seconds,
  }) => outbox.enqueue('daily5_done', {
    'stream': stream,
    'score': score.clamp(0, 5),
    'seconds': seconds.clamp(0, 3600),
    'at': _now().toUtc().toIso8601String(),
  });

  /// One normal "answer" op per quiz question the student answered (the
  /// source's option index: options were shuffled in the file). Cards and
  /// sets have no server question: nothing to send for them.
  /// [source]: for the brain only (daily5 / challenge (half weight) / game).
  Future<void> recordAnswers(
    List<GameQuestion> questions,
    List<int> answers, {
    String source = BrainSource.daily5,
  }) async {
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
    final b = brain;
    if (b != null && b.on) {
      await b.answers([
        for (var i = 0; i < questions.length && i < answers.length; i++)
          BrainAnswer(
            questionId: questions[i].questionId,
            ref: questions[i].questionId == null ? questions[i].poolId : null,
            correct: answers[i] == questions[i].correct,
            source: source,
          ),
      ]);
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
  // the saved copy is the fallback: skip at once with no data, 12 s at most
  final r = await NetHealth.instance.guard(() {
    NetHealth.instance.skipIfNoData();
    return client.get(url).timeout(const Duration(seconds: 12));
  });
  if (r.statusCode != 200) throw http.ClientException('${r.statusCode}', url);
  return r.bodyBytes;
}

final coreLoopRepositoryProvider = Provider<CoreLoopRepository>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return CoreLoopRepository(
    fetch: (url) => _get(client, url),
    outbox: ref.watch(outboxRepositoryProvider),
    cache: PrefsCoreLoopCache(ref.watch(sharedPrefsProvider)),
    brain: ref.watch(brainProvider),
  );
});
