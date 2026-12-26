import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/auth_repository.dart' show authRepositoryProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/core/core_loop.dart' show GameQuestion;
import '../../ui/fhemt/models.dart' show asMap, asMaps;
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../db/app_database.dart';
import '../learning/learning_providers.dart' show optionSeedProvider, quizRepositoryProvider;
import '../learning/option_order.dart';
import '../learning/quiz_repository.dart';
import '../providers.dart' show appDatabaseProvider;
import '../../core/net/host_fallback.dart';

/// «تحدَّ صديقًا» (launch job 6): the kl-challenge Worker.
/// Our domain first, workers.dev if it does not answer (host_fallback.dart).
const challengeWorkerUrl = 'https://challenge.kampus-link.com';

/// The fixed titles (no free text): key -> shown text in FhemtStrings.
const challengeTitles = ['beat_me', 'chapter_check', 'bac_warmup', 'quick_five', 'revision_duel'];

/// The challenge lengths the student can choose (founder 9 Dec).
const challengeSizes = [5, 10, 20, 30, 40];

/// Does the kl-challenge Worker accept a challenge of [n] questions?
/// Today it takes exactly 5 or 10 (worker.js `[5, 10].includes`). [big] =
/// the Worker update is live (switch p2_challenge_40): any 5..40, so a
/// short selection can be capped to exactly what is on the phone.
bool challengeSizeAccepted(int n, {required bool big}) => big ? n >= 5 && n <= 40 : (n == 5 || n == 10);

/// The real length of the challenge: what the student asked for, capped to
/// the questions on the phone, then down to a length the Worker accepts.
/// 0 = not enough questions for any challenge.
int challengeEffectiveSize(int asked, int available, {required bool big}) {
  for (var n = asked < available ? asked : available; n >= 5; n--) {
    if (challengeSizeAccepted(n, big: big)) return n;
  }
  return 0;
}

/// The Worker's subject list (worker.js SUBJECTS). Others (Mixed, Arabic,
/// French, Islamic studies, Tamazight) are sent as 'general'.
const challengeWorkerSubjects = {'maths', 'physics', 'chemistry', 'svt', 'historyGeo', 'philosophy', 'english', 'general'};

String workerSubject(FSubject s) => challengeWorkerSubjects.contains(s.name) ? s.name : FSubject.general.name;

/// [n] questions taken in turn from each group (a subject or a chapter),
/// each group shuffled: an even mix. Fewer than [n] -> all there is.
List<T> spreadPick<T>(List<List<T>> groups, int n, Random rnd) {
  final queues = [
    for (final g in groups)
      if (g.isNotEmpty) ([...g]..shuffle(rnd)),
  ]..shuffle(rnd);
  final out = <T>[];
  for (var i = 0; out.length < n && queues.any((q) => i < q.length); i++) {
    for (final q in queues) {
      if (i < q.length && out.length < n) out.add(q[i]);
    }
  }
  return out..shuffle(rnd);
}

/// One question picked on this phone: its ids (what the Worker gets) and the
/// game question the creator plays.
class PickedQuestion {
  const PickedQuestion({
    required this.moduleId,
    required this.lessonId,
    required this.question,
    this.seed = '',
  });
  final int moduleId, lessonId;
  final QuizQuestion question;

  /// The creator's option order. Display only: the Worker gets ids, never
  /// an order, and gives every friend ONE board of its own (shuffleFor).
  final String seed;

  Map<String, int> get ids => {
    'module_id': moduleId,
    'lesson_id': lessonId,
    'question_id': question.id,
  };

  List<int> get _order =>
      optionOrder(question.id, seed, question.options.length, options: question.options);

  GameQuestion get game => GameQuestion(
    question: question.prompt,
    options: [for (final i in _order) question.options[i]],
    correct: _order.indexOf(question.correctIndex),
    solution: question.explanation,
    year: question.bacYear,
    questionId: question.id,
    lessonId: lessonId,
    // shown -> source: the answer op sends the source's index
    optionOrder: _order,
  );
}

/// A chapter the student can challenge on (its lessons are on the phone).
class ChallengeChapter {
  const ChallengeChapter({
    required this.subject,
    required this.number,
    required this.title,
    required this.lessonIds,
  });
  final FSubject subject;
  final int number;
  final Map<String, dynamic> title;
  final List<int> lessonIds;
}

/// A challenge as the Worker returns it.
class Challenge {
  const Challenge(this.raw);
  final Map<String, dynamic> raw;

  String get code => '${raw['code']}';
  String get title => '${raw['title']}';
  FSubject get subject => FSubject.parse(raw['subject']);
  int get size => raw['size'] is int ? raw['size'] as int : questionsRaw.length;
  bool get expired => raw['expired'] == true;
  List<Map<String, dynamic>> get questionsRaw => asMaps(raw['questions']);
  List<Map<String, dynamic>> get results => asMaps(raw['results']);
  Map<String, dynamic> get creator => asMap(raw['creator']);
  Map<String, dynamic>? get mine =>
      results.where((r) => r['me'] == true).firstOrNull;

  /// I played against at least one friend and nobody has a better or the
  /// same score.
  bool get won {
    final me = mine?['score'];
    final others = results.where((r) => r['me'] != true);
    return me is num && others.isNotEmpty && others.every((r) => r['score'] is! num || (r['score'] as num) < me);
  }

  /// The board the Worker made (already shuffled, the same for every
  /// friend). Only true/false pairs and label options go back to their
  /// natural order on screen.
  List<GameQuestion> questions(String lang) => [for (final q in _board(lang)) _natural(q)];

  static GameQuestion _natural(GameQuestion q) {
    final o = q.optionOrder;
    final n = q.options.length;
    if (o == null || o.length != n || o.toSet().length != n || !keepsNaturalOrder(q.options)) return q;
    final back = [for (var i = 0; i < n; i++) i]..sort((a, b) => o[a].compareTo(o[b]));
    return GameQuestion(
      question: q.question,
      options: [for (final i in back) q.options[i]],
      correct: back.indexOf(q.correct),
      solution: q.solution,
      questionId: q.questionId,
      lessonId: q.lessonId,
      optionOrder: [for (final i in back) o[i]],
    );
  }

  List<GameQuestion> _board(String lang) => [
    for (final q in questionsRaw)
      GameQuestion(
        question: '${asMap(q[lang])['prompt'] ?? asMap(q['ar'])['prompt'] ?? ''}',
        options: [
          for (final o in (asMap(q[lang])['options'] ?? asMap(q['ar'])['options']) as List? ?? const [])
            '$o',
        ],
        correct: q['correct'] is int ? q['correct'] as int : 0,
        solution: '${asMap(q[lang])['solution'] ?? asMap(q['ar'])['solution'] ?? ''}',
        questionId: q['question_id'] is int ? q['question_id'] as int : null,
        lessonId: q['lesson_id'] is int ? q['lesson_id'] as int : null,
        optionOrder: q['option_order'] is List
            ? [for (final i in q['option_order'] as List) i is int ? i : 0]
            : null,
      ),
  ];
}

class ChallengeException implements Exception {
  const ChallengeException(this.code);
  final String code; // signed_out, no_username, not_published, offline, not_found, expired, bad_request
}

typedef ChallengeHttp =
    Future<http.Response> Function(
      String method,
      Uri url,
      Map<String, String> headers, [
      String? body,
    ]);

Future<http.Response> _http(
  String method,
  Uri url,
  Map<String, String> headers, [
  String? body,
]) => HostFallback.send(
  url,
  (u) => (method == 'POST'
          ? http.post(u, headers: headers, body: body)
          : http.get(u, headers: headers))
      .timeout(const Duration(seconds: 12)),
);

class ChallengeRepository {
  ChallengeRepository({
    required this.db,
    required this.quiz,
    required this.prefs,
    required this.send,
    required this.token,
    this.seed = _noSeed,
    Random? random,
  }) : _rnd = random ?? Random();

  final AppDatabase db;
  final QuizRepository quiz;
  final SharedPreferences prefs;
  final ChallengeHttp send;
  final String? Function() token;

  /// Per student, for the option order ([optionSeedProvider]).
  final String Function() seed;
  static String _noSeed() => '';
  final Random _rnd;

  /// Chapters with lessons on this phone, for these modules.
  Future<List<ChallengeChapter>> chapters(List<int> moduleIds) async {
    final rows = await (db.select(db.lessons)
          ..where((t) => t.moduleId.isIn(moduleIds))
          ..orderBy([(t) => OrderingTerm.asc(t.position)]))
        .get();
    final byKey = <String, ChallengeChapter>{};
    for (final l in rows) {
      Map<String, dynamic> unit = const {};
      try {
        unit = asMap(jsonDecode(l.unitJson ?? '{}'));
      } catch (_) {}
      final n = unit['number'] is int ? unit['number'] as int : 1;
      final subject = subjectForModule(l.moduleId);
      // by module: subjects without their own colour (GE) share one name
      final key = '${l.moduleId.abs()}:$n';
      final c = byKey[key];
      byKey[key] = ChallengeChapter(
        subject: subject,
        number: n,
        title: c?.title ?? asMap(unit['title']),
        lessonIds: [...?c?.lessonIds, l.id],
      );
    }
    final out = byKey.values.toList()
      ..sort((a, b) => a.subject == b.subject
          ? a.number.compareTo(b.number)
          : a.subject.index.compareTo(b.subject.index));
    return out;
  }

  /// Every usable reviewed question of the chapter on this phone (no
  /// pictures: the friend's phone must show them as they are).
  Future<List<PickedQuestion>> questionsOf(ChallengeChapter chapter, String lang) async {
    final all = <PickedQuestion>[];
    for (final lessonId in chapter.lessonIds) {
      final lesson = await (db.select(db.lessons)..where((t) => t.id.equals(lessonId))).getSingleOrNull();
      if (lesson == null) continue;
      for (final q in await quiz.questions(lessonId, lang)) {
        if (q.figure != null || q.optionFigures.any((f) => f != null)) continue;
        if (q.options.length < 2 || q.options.length > 6 || q.prompt.trim().isEmpty) continue;
        all.add(PickedQuestion(moduleId: lesson.moduleId, lessonId: lessonId, question: q, seed: seed()));
      }
    }
    return all;
  }

  /// [n] random questions of the chapter. Fewer than [n] -> what there is.
  Future<List<PickedQuestion>> pick(ChallengeChapter chapter, int n, String lang) async =>
      spreadPick([await questionsOf(chapter, lang)], n, _rnd);

  Map<String, String> _headers() {
    final t = token();
    if (t == null) throw const ChallengeException('signed_out');
    return {'authorization': 'Bearer $t', 'content-type': 'application/json'};
  }

  Never _fail(http.Response r) {
    String code = 'bad_request';
    try {
      code = '${jsonDecode(utf8.decode(r.bodyBytes))['error'] ?? code}';
    } catch (_) {}
    throw ChallengeException(code);
  }

  Future<Challenge> create({
    required String title,
    required FSubject subject,
    int? chapter,
    required List<PickedQuestion> picked,
    required int score,
    required int seconds,
  }) async {
    final http.Response r;
    try {
      r = await send('POST', Uri.parse('$challengeWorkerUrl/v1/challenges'), _headers(), jsonEncode({
        'title': title,
        'subject': workerSubject(subject),
        'chapter': ?chapter, // one chapter only; none for Mixed / several
        'items': [for (final p in picked) p.ids],
        'score': score,
        'seconds': seconds,
      }));
    } on ChallengeException {
      rethrow;
    } catch (_) {
      throw const ChallengeException('offline');
    }
    if (r.statusCode != 200) _fail(r);
    final b = asMap(jsonDecode(utf8.decode(r.bodyBytes)));
    final c = Challenge(asMap(b['challenge']));
    await _keep(c);
    return c;
  }

  Future<void> _keep(Challenge c) => prefs.setString('challenge:${c.code}', jsonEncode(c.raw));

  /// The challenge (kept on the phone: plays offline once opened).
  Future<Challenge> open(String code) async {
    try {
      final r = await send('GET', Uri.parse('$challengeWorkerUrl/v1/challenges/$code'), _headers());
      if (r.statusCode != 200) _fail(r);
      final saved = prefs.getString('challenge:$code');
      final c = Challenge(asMap(jsonDecode(utf8.decode(r.bodyBytes))));
      // the questions do not change: keep the saved ones when a later view leaves them out
      if (c.questionsRaw.isEmpty && saved != null) {
        final old = asMap(jsonDecode(saved));
        final merged = Challenge({...c.raw, 'questions': old['questions']});
        await _keep(merged);
        return merged;
      }
      await _keep(c);
      return c;
    } on ChallengeException catch (e) {
      if (e.code != 'offline' && e.code != 'bad_request') rethrow;
    } catch (_) {}
    final saved = prefs.getString('challenge:$code');
    if (saved == null) throw const ChallengeException('offline');
    return Challenge(asMap(jsonDecode(saved)));
  }

  /// The player's score (one per player; the server ignores a second one).
  Future<Challenge> score(String code, int score, int seconds) async {
    final http.Response r;
    try {
      r = await send('POST', Uri.parse('$challengeWorkerUrl/v1/challenges/$code/score'), _headers(),
          jsonEncode({'score': score, 'seconds': seconds}));
    } on ChallengeException {
      rethrow;
    } catch (_) {
      await prefs.setString('challenge_pending_score:$code', jsonEncode({'score': score, 'seconds': seconds}));
      throw const ChallengeException('offline');
    }
    if (r.statusCode == 410) {
      throw const ChallengeException('expired');
    }
    if (r.statusCode != 200) _fail(r);
    await prefs.remove('challenge_pending_score:$code');
    final saved = asMap(jsonDecode(prefs.getString('challenge:$code') ?? '{}'));
    final c = Challenge({...asMap(jsonDecode(utf8.decode(r.bodyBytes))), 'questions': saved['questions']});
    await _keep(c);
    return c;
  }

  /// A score saved offline, sent when the challenge is opened again online.
  Future<void> flush(String code) async {
    final p = prefs.getString('challenge_pending_score:$code');
    if (p == null) return;
    final v = asMap(jsonDecode(p));
    try {
      await score(code, v['score'] as int, (v['seconds'] as int?) ?? 0);
    } catch (_) {}
  }
}

final challengeHttpProvider = Provider<ChallengeHttp>((ref) => _http);

final challengeRepositoryProvider = Provider<ChallengeRepository>(
  (ref) => ChallengeRepository(
    db: ref.watch(appDatabaseProvider),
    quiz: ref.watch(quizRepositoryProvider),
    prefs: ref.watch(sharedPrefsProvider),
    send: ref.watch(challengeHttpProvider),
    seed: () => ref.read(optionSeedProvider),
    token: () => ref.read(authRepositoryProvider).session?.accessToken,
  ),
);
