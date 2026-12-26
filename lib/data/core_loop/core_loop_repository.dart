import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../brain/brain_providers.dart' show brainProvider;
import '../brain/brain_service.dart';
import '../content/content_source.dart' show cdnBaseUrl;
import '../profile/tech_option.dart' show techOptionModules, techOptionProvider;
import '../providers.dart';
import '../sync/outbox_repository.dart';
import '../../core/connectivity/net_health.dart';
import 'daily5_phone.dart';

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
  /// The newest past copy of each folder stays: it is what a student who is
  /// offline for days plays (see [CoreLoopRepository.loadDaily5]).
  /// Returns how many copies were dropped.
  static Future<int> prune(SharedPreferences prefs, DateTime now) async {
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = RegExp(r'^(.*/)(\d{4})-(\d{2})-(\d{2})\.json(\.miss)?$');
    var dropped = 0;
    final past = <(String key, String folder, DateTime day, bool miss)>[];
    final newest = <String, DateTime>{};
    for (final k in prefs.getKeys()) {
      if (!k.startsWith('${_prefix}v1/daily5/')) continue;
      final m = day.firstMatch(k);
      if (m == null) continue;
      final d = DateTime.utc(int.parse(m.group(2)!), int.parse(m.group(3)!), int.parse(m.group(4)!));
      if (d.isAfter(today)) continue;
      final folder = m.group(1)!, miss = m.group(5) != null;
      past.add((k, folder, d, miss));
      final best = newest[folder];
      if (!miss && (best == null || d.isAfter(best))) newest[folder] = d;
    }
    // the set being played today is never taken away
    final set = prefs.getString('$_prefix${CoreLoopRepository._setKey}') ?? '';
    for (final (key, folder, d, miss) in past) {
      if (set.contains('"${key.substring(_prefix.length)}"')) continue;
      if (today.difference(d).inDays > 2 && (miss || d != newest[folder])) {
        await prefs.remove(key);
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
    this.techModule,
    this.phoneQuestions,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CdnFetch fetch;
  final OutboxRepository outbox;
  final CoreLoopCache? cache;

  /// Brain V1 (no-op while its switch is off).
  final Brain? brain;

  /// The technology module of a TM student (3016-3019), null = not chosen.
  final int? Function()? techModule;

  /// A Daily 5 made of what is on the phone (daily5_phone.dart).
  final Future<Map<String, Object?>?> Function(String day)? phoneQuestions;
  final DateTime Function() _now;

  static const timeout = Duration(seconds: 12);

  /// Today in Algiers (UTC+1, no summer time).
  String algiersDay() => _dayAt(0);

  /// Today + [offset] days, in Algiers.
  String _dayAt(int offset) {
    final t = _now().toUtc().add(const Duration(hours: 1));
    final d = DateTime.utc(t.year, t.month, t.day + offset);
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
    } catch (e) {
      // not published: remembered for today (see [_missedToday])
      if (e is http.ClientException && e.message == '404' && path.startsWith('v1/daily5/')) {
        await cache?.write(_missKey(path), algiersDay());
      }
      return cache?.read(path);
    }
  }

  static String _missKey(String path) => '$path.miss';

  /// The CDN already said "no such file" today: not asked again before tomorrow.
  bool _missedToday(String path) => cache?.read(_missKey(path)) == algiersDay();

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

  /// The folders of [stream]'s Daily 5, best first. TM (mtm): the student's
  /// technology option has its own files (`mtm-3017`), then the shared ones.
  List<String> _folders(String stream) {
    final m = stream == 'mtm' ? techModule?.call() : null;
    return [if (m != null) '$stream-$m', stream];
  }

  static const _setKey = 'daily5_set';

  /// How far back an older day's file is looked for on the phone.
  static const _lookBackDays = 60;

  /// Today's «تحدي اليوم» of [stream]; works offline once fetched (the
  /// week ahead is kept by [prefetchDaily5Ahead]).
  ///
  /// Never empty when anything at all is reachable: today's file, else the
  /// newest older one on the phone, else the starter file, else questions of
  /// the lessons on the phone. Always this stream's. The file chosen first is
  /// kept for the whole day: the answers are saved by their place in it.
  Future<List<GameQuestion>?> loadDaily5(String stream, String lang) async {
    final day = algiersDay();
    final kept = _setOf(stream, day);
    if (kept != null) {
      final saved = _parse(cache?.read(kept) ?? '', lang);
      if (saved != null) return saved;
    }
    Future<List<GameQuestion>?> take(String path, List<GameQuestion>? qs) async {
      // only a file that is on the phone can be kept for the day
      if (qs != null && cache?.read(path) != null) {
        await cache?.write(_setKey, jsonEncode({'day': day, 'stream': stream, 'path': path}));
      }
      return qs;
    }

    final folders = _folders(stream);
    for (final f in folders) {
      final path = 'v1/daily5/$f/$day.json';
      if (f != stream && _missedToday(path)) continue;
      final qs = await _questions(path, lang);
      if (qs != null) return take(path, qs);
    }
    for (var back = 1; back <= _lookBackDays; back++) {
      for (final f in folders) {
        final path = 'v1/daily5/$f/${_dayAt(-back)}.json';
        final qs = _parse(cache?.read(path) ?? '', lang);
        if (qs != null) return take(path, qs);
      }
    }
    final starter = 'v1/starter/$stream.json';
    final first = _parse(cache?.read(starter) ?? '', lang) ?? await _questions(starter, lang);
    if (first != null) return take(starter, first);
    try {
      final doc = await phoneQuestions?.call(day);
      if (doc == null) return null;
      final path = 'v1/daily5/phone-$stream/$day.json';
      final text = jsonEncode(doc);
      final qs = _parse(text, lang);
      if (qs != null) await cache?.write(path, text);
      return await take(path, qs);
    } catch (e) {
      appLog.info('daily5 from the phone: ${e.runtimeType}');
      return null;
    }
  }

  /// The file already used today for [stream], or null.
  String? _setOf(String stream, String day) {
    try {
      final v = jsonDecode(cache?.read(_setKey) ?? 'null');
      return v is Map && v['day'] == day && v['stream'] == stream && v['path'] is String ? v['path'] as String : null;
    } on FormatException {
      return null;
    }
  }

  /// The next 7 days (a few KB each) so tomorrow's set is ready offline.
  /// A day not published yet is simply skipped (asked once a day at most).
  /// A TM option's folder stops at its first missing day: its files are
  /// published in order, and the shared file of that day is kept instead.
  Future<void> prefetchDaily5Ahead(String stream, {int days = 7}) async {
    final folders = _folders(stream);
    var option = folders.length > 1;
    for (var i = 0; i < days; i++) {
      final day = _dayAt(i);
      if (option) {
        final path = 'v1/daily5/${folders.first}/$day.json';
        if (cache?.read(path) == null && !_missedToday(path)) await _file(path);
        if (cache?.read(path) != null) continue;
        if (_missedToday(path)) option = false;
      }
      final path = 'v1/daily5/$stream/$day.json';
      if (cache?.read(path) != null || _missedToday(path)) continue;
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
    techModule: () => techOptionModules[ref.read(techOptionProvider).option],
    phoneQuestions: (day) => daily5FromPhone(ref.read(appDatabaseProvider), day),
  );
});
