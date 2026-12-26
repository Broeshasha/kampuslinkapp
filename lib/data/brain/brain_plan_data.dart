import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;

import '../../brain/elo.dart';
import '../../brain/fsrs.dart';
import '../../brain/plan_core.dart';
import '../../brain/planner.dart';
import '../../brain/planner.dart' as planner show longerOffer;
import '../../brain/recap_notes.dart';
import '../../ui/fhemt/tokens.dart' show FSubject, subjectForModule;
import '../content/content_source.dart' show cdnBaseUrl;
import '../db/app_database.dart';
import '../../core/connectivity/net_health.dart';
import 'package:flutter/foundation.dart' show compute;

/// Brain V1 stage 2 on the phone: what the picker / planner read, from the
/// local database (V2 rows under -moduleId, their meta, the brain's skill
/// state and FSRS cards) and from the brain CDN files (v2/brain/...).
/// Everything here is only called while the brain switch is on.

/// The CDN folder of a module's subject (`v2/brain/<subject>/...`). null = none.
/// The brain files cover the SE + M modules and the languages; TM (3015-3020)
/// and GE (3021-3024) have none yet.
String? brainSubjectOf(int moduleId) => moduleId >= 3015 && moduleId <= 3024 ? null : switch (subjectForModule(moduleId)) {
  FSubject.maths => 'math',
  FSubject.physics => 'phy',
  FSubject.chemistry => 'chem',
  FSubject.svt => 'svt',
  FSubject.historyGeo => 'hg',
  FSubject.philosophy => 'philo',
  FSubject.english => 'eng',
  FSubject.arabic => 'ar',
  FSubject.french => 'fr',
  _ => null,
};

/// Plan item ids: `q:<question id>` / `c:<card id>`.
String qItem(int id) => 'q:$id';
String cItem(int id) => 'c:$id';
int? itemNumber(String id) => int.tryParse(id.substring(2));

Object? _decode(String? raw) {
  if (raw == null) return null;
  try {
    return jsonDecode(raw);
  } on FormatException {
    return null;
  }
}

Map<String, dynamic> _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};

/// A text in the student's language from {ar, fr, en} (else any).
String? pickLang(Object? m, String lang) {
  if (m is String) return m.isEmpty ? null : m;
  if (m is! Map) return null;
  for (final k in [lang, 'ar', 'fr', 'en']) {
    final v = m[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return null;
}

// ---------------------------------------------------------------------------
// CDN files (v2/brain/...): fetched at most once a day, kept in key_values.
// ---------------------------------------------------------------------------

typedef BrainFetch = Future<http.Response> Function(Uri url);

class BrainCdn {
  BrainCdn(this._db, {BrainFetch? fetch, required this.today, this.weekly, DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _fetch = fetch ??
          ((u) => NetHealth.instance.guard(() {
                // the stored copy is used: no waiting while "no data"
                NetHealth.instance.skipIfNoData();
                return http.get(u).timeout(const Duration(seconds: 12));
              }));

  final AppDatabase _db;
  final BrainFetch _fetch;
  final int Function() today;

  /// Data saver on mobile data (polish 8): a stored file is checked again
  /// after 7 days instead of every day.
  final Future<bool> Function()? weekly;
  final DateTime Function() _now;

  /// Final answers only (a file, or "not published" = 404), with their day.
  /// A failed download is never kept here: it is asked again.
  final Map<String, ({int day, Map<String, dynamic>? body})> _mem = {};

  /// After a failed download (no network, server error, broken file) the same
  /// file waits this long, so one screen never waits for it many times.
  static const retryAfter = Duration(seconds: 30);
  final Map<String, DateTime> _failedAt = {};

  static String key(String path) => 'brain:cdn:$path';

  bool _justFailed(String path) {
    final at = _failedAt[path];
    return at != null && _now().difference(at).abs() < retryAfter;
  }

  /// The decoded file, or null when it is not published (404, remembered for
  /// the day) or not reached yet (asked again after [retryAfter]).
  Future<Map<String, dynamic>?> json(String path) async {
    final day = today();
    final kept = _mem[path];
    if (kept != null && kept.day == day) return kept.body;
    final row = await (_db.select(_db.keyValues)..where((t) => t.name.equals(key(path)))).getSingleOrNull();
    final stored = _map(_decode(row?.value));
    final old = stored['body'] is Map ? _map(stored['body']) : null;
    final storedDay = stored['day'];
    var stale = storedDay != day;
    if (stale && old != null && storedDay is int && day - storedDay < 7 && weekly != null) {
      stale = !await weekly!();
    }
    if (!stale) {
      _mem[path] = (day: day, body: old);
      return old;
    }
    if (_justFailed(path)) return old;
    final Map<String, dynamic>? body;
    try {
      final r = await _fetch(Uri.parse('$cdnBaseUrl$path'));
      if (r.statusCode == 200) {
        // polish 12: a big file (ladder, placement bank) is decoded off
        // the main thread, so the screen never stutters
        final v = r.bodyBytes.length > 64 * 1024
            ? await compute(_decodeBytes, r.bodyBytes)
            : jsonDecode(utf8.decode(r.bodyBytes));
        if (v is! Map) throw const FormatException('not a brain file');
        body = v.cast<String, dynamic>();
      } else if (r.statusCode == 404) {
        body = null;
      } else {
        throw http.ClientException('brain file: http ${r.statusCode}');
      }
    } catch (_) {
      // offline / server trouble: the stored copy (or nothing) for now
      _failedAt[path] = _now();
      return old;
    }
    _failedAt.remove(path);
    _mem[path] = (day: day, body: body);
    await _db.into(_db.keyValues).insertOnConflictUpdate(
      KeyValuesCompanion(name: Value(key(path)), value: Value(jsonEncode({'day': day, 'body': body}))),
    );
    return body;
  }

  Future<Map<String, double>> bacPoints(String subject) async {
    final f = await json('v2/brain/$subject/bac_frequency.json');
    final s = _map(f?['skills']);
    return {
      for (final e in s.entries)
        if (_map(e.value)['points'] is num) e.key: (_map(e.value)['points'] as num).toDouble(),
    };
  }

  /// Skill texts (short title, key idea, hint, worked example) and option -> misconception maps.
  Future<BrainLadder> ladder(String subject) async => BrainLadder.fromJson(await json('v2/brain/$subject/ladder.json'));

  Future<Map<String, BrainMisconception>> misconceptions(String subject) async {
    final f = await json('v2/brain/misconceptions/$subject.json');
    final out = <String, BrainMisconception>{};
    for (final m in (f?['misconceptions'] is List ? f!['misconceptions'] as List : const [])) {
      final j = _map(m);
      final id = j['misconception_id'];
      if (id is String) out[id] = BrainMisconception(id, j['text'], j['fix']);
    }
    return out;
  }

  /// The subject's placement bank: [(question json)] in bank order (clusters in order).
  Future<List<Map<String, dynamic>>> placementBank(String subject) async {
    final f = await json('v2/brain/$subject/placement.json');
    final out = <Map<String, dynamic>>[];
    for (final c in (f?['clusters'] is List ? f!['clusters'] as List : const [])) {
      final cj = _map(c);
      for (final q in (cj['questions'] is List ? cj['questions'] as List : const [])) {
        out.add({..._map(q), 'cluster': cj['cluster_id']});
      }
    }
    return out;
  }
}

class BrainMisconception {
  const BrainMisconception(this.id, this.text, this.fix);
  final String id;
  final Object? text;
  final Object? fix;
}

class BrainLadder {
  const BrainLadder({this.skills = const {}, this.options = const {}});

  /// skill -> {short_title, key_idea, hint, worked_example: {problem, steps, answer}}
  final Map<String, Map<String, dynamic>> skills;

  /// `<module>:<chapter>:<question ref>` -> {option index: misconception id}
  final Map<String, Map<String, String>> options;

  bool get isEmpty => skills.isEmpty;

  factory BrainLadder.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const BrainLadder();
    return BrainLadder(
      skills: {for (final e in _map(j['skills']).entries) e.key: _map(e.value)},
      options: {
        for (final e in _map(j['option_misconceptions']).entries)
          e.key: {for (final o in _map(e.value).entries) if (o.value is String) o.key: o.value as String},
      },
    );
  }

  String? hint(String? skill, String lang) => pickLang(skills[skill]?['hint'], lang);
  String? keyIdea(String? skill, String lang) => pickLang(skills[skill]?['key_idea'], lang);
  String? shortTitle(String? skill, String lang) => pickLang(skills[skill]?['short_title'], lang);

  /// (problem, steps, answer) or null.
  ({String problem, List<String> steps, String? answer})? workedExample(String? skill, String lang) {
    final w = _map(skills[skill]?['worked_example']);
    final p = pickLang(w['problem'], lang);
    if (p == null) return null;
    return (
      problem: p,
      steps: [for (final s in (w['steps'] is List ? w['steps'] as List : const [])) ?pickLang(s, lang)],
      answer: pickLang(w['answer'], lang),
    );
  }
}

// ---------------------------------------------------------------------------
// One module's items and skills from the local database
// ---------------------------------------------------------------------------

class BrainSkillInfo {
  const BrainSkillInfo({required this.skill, this.title, required this.chapter});
  final PlanSkill skill;

  /// {ar, fr, en} short title (from the chapter payload), may be null.
  final Object? title;
  final String chapter;
}

class BrainModuleData {
  BrainModuleData({
    required this.moduleId,
    required this.skills,
    required this.items,
    required this.lessonOf,
    required this.refOf,
    required this.chapterOf,
  });

  final int moduleId;
  final List<BrainSkillInfo> skills;
  final List<PlanItem> items;

  /// item id -> its lesson id / its content ref / its chapter ref
  final Map<String, int> lessonOf;
  final Map<String, String> refOf;
  final Map<String, String> chapterOf;

  bool get usable => skills.isNotEmpty && items.any((i) => !i.isCard);

  String? skillTitle(String? skill, String lang, [BrainLadder? ladder]) {
    if (skill == null) return null;
    for (final s in skills) {
      if (s.skill.id == skill) return pickLang(s.title, lang) ?? ladder?.shortTitle(skill, lang);
    }
    return ladder?.shortTitle(skill, lang);
  }
}

/// Key of the chapter skills saved from the V2 chapter payload (content_v2_study).
String brainSkillsKey(int moduleId, String chapter) => 'cv2:sk:$moduleId:$chapter';

String? chapterOfUnit(String? unitJson) {
  final u = _map(_decode(unitJson));
  final r = u['ref'];
  return r is String && r.isNotEmpty ? r : null;
}

/// Reads the V2 rows of [moduleId] (stored under -moduleId) with their meta.
/// [perSkillCap]: lite phones keep at most this many questions per skill.
Future<BrainModuleData> loadBrainModule(AppDatabase db, int moduleId, {Map<String, Object?>? misconceptionMap, int? perSkillCap}) async {
  final local = -moduleId;
  final lessons = await (db.select(db.lessons)
        ..where((t) => t.moduleId.equals(local))
        ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.id)]))
      .get();
  final lessonChapter = <int, String>{for (final l in lessons) l.id: chapterOfUnit(l.unitJson) ?? ''};
  final metaRows = lessons.isEmpty
      ? const <KeyValueRow>[]
      : await (db.select(db.keyValues)..where((t) => t.name.isIn([for (final l in lessons) 'meta:${l.id}']))).get();
  final meta = <int, Map<String, dynamic>>{
    for (final r in metaRows) int.parse(r.name.substring(5)): _map(_decode(r.value)),
  };
  final ids = [for (final l in lessons) l.id];
  final qs = ids.isEmpty
      ? const <QuestionRow>[]
      : await (db.select(db.questions)
              ..where((t) => t.lessonId.isIn(ids))
              ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.id)]))
            .get();
  final cs = ids.isEmpty
      ? const <CardRow>[]
      : await (db.select(db.cards)
              ..where((t) => t.lessonId.isIn(ids))
              ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.id)]))
            .get();
  final items = <PlanItem>[];
  final lessonOf = <String, int>{}, refOf = <String, String>{}, chapterOf = <String, String>{};
  final firstSeen = <String, (String, int)>{}; // skill -> (chapter, order) when no skill list
  var order = 0;
  final perSkill = <String, int>{};
  final mcs = misconceptionMap ?? const {};
  void add(String id, int lessonId, Object? m, bool card) {
    final mm = _map(m);
    final skill = mm['skill_id'] is String && (mm['skill_id'] as String).isNotEmpty ? mm['skill_id'] as String : null;
    if (skill == null) return;
    if (!card && perSkillCap != null) {
      final n = perSkill[skill] ?? 0;
      if (n >= perSkillCap) return;
      perSkill[skill] = n + 1;
    }
    final d = mm['difficulty'] is num ? (mm['difficulty'] as num).toInt() : null;
    final chapter = lessonChapter[lessonId] ?? '';
    final ref = mm['ref'] is String ? mm['ref'] as String : null;
    final mc = ref == null ? null : mcs['$moduleId:$chapter:$ref'];
    items.add(PlanItem(
      id: id,
      kind: card ? 'card' : 'q',
      skill: skill,
      difficulty: d != null && d >= 1 && d <= 3 ? d : null,
      expectedTimeS: mm['expected_time_s'] is num ? mm['expected_time_s'] as num : (card ? 12 : null),
      mc: mc is Map ? {for (final e in mc.entries) '${e.key}': '${e.value}'} : const {},
    ));
    lessonOf[id] = lessonId;
    if (ref != null) refOf[id] = ref;
    chapterOf[id] = chapter;
    firstSeen.putIfAbsent(skill, () => (chapter, order++));
  }

  for (final q in qs) {
    add(qItem(q.id), q.lessonId, _map(meta[q.lessonId]?['q'])['${q.id}'], false);
  }
  for (final c in cs) {
    add(cItem(c.id), c.lessonId, _map(meta[c.lessonId]?['c'])['${c.id}'], true);
  }

  // skills: the chapter payloads' lists (with prerequisites), else what the items name
  final chapters = <String>[];
  for (final l in lessons) {
    final ch = lessonChapter[l.id] ?? '';
    if (!chapters.contains(ch)) chapters.add(ch);
  }
  final skills = <BrainSkillInfo>[];
  final have = <String>{};
  final stored = chapters.isEmpty
      ? const <KeyValueRow>[]
      : await (db.select(db.keyValues)..where((t) => t.name.isIn([for (final c in chapters) brainSkillsKey(moduleId, c)]))).get();
  final byChapter = {for (final r in stored) r.name.substring(brainSkillsKey(moduleId, '').length): _decode(r.value)};
  for (final ch in chapters) {
    final list = byChapter[ch];
    if (list is! List) continue;
    final sorted = [for (final s in list) _map(s)]
      ..sort((a, b) => ((a['position'] as num?) ?? 0).compareTo((b['position'] as num?) ?? 0));
    for (final s in sorted) {
      final id = s['skill_id'];
      if (id is! String || have.contains(id)) continue;
      have.add(id);
      skills.add(BrainSkillInfo(
        skill: PlanSkill(
          id: id,
          chapter: ch,
          order: (s['position'] as num?)?.toInt() ?? 0,
          prereqs: [for (final p in (s['prerequisites'] is List ? s['prerequisites'] as List : const [])) '$p'],
          bacPriority: s['bac_priority'] is String ? s['bac_priority'] as String : null,
        ),
        title: s['short_title'] ?? s['name'],
        chapter: ch,
      ));
    }
  }
  final rest = firstSeen.entries.where((e) => !have.contains(e.key)).toList()
    ..sort((a, b) {
      final c = chapters.indexOf(a.value.$1).compareTo(chapters.indexOf(b.value.$1));
      return c != 0 ? c : a.value.$2.compareTo(b.value.$2);
    });
  for (final e in rest) {
    skills.add(BrainSkillInfo(skill: PlanSkill(id: e.key, chapter: e.value.$1), chapter: e.value.$1));
  }
  // curriculum order: chapter order, then position
  final pos = {for (var i = 0; i < skills.length; i++) skills[i].skill.id: i};
  skills.sort((a, b) {
    final c = chapters.indexOf(a.chapter).compareTo(chapters.indexOf(b.chapter));
    return c != 0 ? c : pos[a.skill.id]!.compareTo(pos[b.skill.id]!);
  });
  return BrainModuleData(
    moduleId: moduleId,
    skills: skills,
    items: items,
    lessonOf: lessonOf,
    refOf: refOf,
    chapterOf: chapterOf,
  );
}

/// The module's reviewed FSRS cards keyed by plan item id.
Map<String, FsrsCard> planCards(List<FsrsCard> cards) => {for (final c in cards) cItem(c.id): c};

// ---------------------------------------------------------------------------
// The phone's stage 2 state (one small JSON in key_values)
// ---------------------------------------------------------------------------

const brainPlanStateKey = 'brain:p2';
String brainSeenKey(int moduleId) => 'brain:p2:seen:$moduleId';
const brainPlanKey = 'brain:p2:plan';
const brainPicksKey = 'brain:p2:picks';

/// Settings and small logs of stage 2 (spec 10, 11, 14, 15).
class BrainPlanState {
  BrainPlanState(Map<String, dynamic> j) : _j = j;
  factory BrainPlanState.empty() => BrainPlanState({});

  final Map<String, dynamic> _j;
  Map<String, dynamic> toJson() => _j;

  int get minutes => (_j['minutes'] as num?)?.toInt() ?? defaultMinutes;
  set minutes(int m) => _j['minutes'] = minuteChoices.contains(m) ? m : defaultMinutes;

  bool get hideBac => _j['hide_bac'] == true;
  set hideBac(bool v) => _j['hide_bac'] = v;

  double speed(int moduleId) => (_map(_j['speed'])['$moduleId'] as num?)?.toDouble() ?? 1.0;
  void setSpeed(int moduleId, double s) => _j['speed'] = {..._map(_j['speed']), '$moduleId': s};

  List<PlanHistory> get history => [
    for (final h in (_j['history'] is List ? _j['history'] as List : const [])) PlanHistory.fromJson(_map(h)),
  ];

  /// Today's session result (replaces today's entry; keeps the last 10 days).
  /// [newCards]: new cards learned in this session; the day's entry keeps the
  /// sum as "new" (backlog safety valve, advisor 17 Dec evening).
  void recordSession(int day, double doneS, {required bool quit, required bool short, int newCards = 0}) {
    final list = [for (final h in history) if (h.day != day) h];
    final old = history.where((h) => h.day == day).toList();
    final total = doneS + (old.isEmpty ? 0.0 : old.first.doneS);
    final learned = newCards + (old.isEmpty ? 0 : old.first.newCards ?? 0);
    list.add(PlanHistory(
        day: day, doneS: total, quit: quit && (old.isEmpty || old.first.quit), short: short, newCards: learned));
    _j['history'] = [for (final h in list.skip(list.length > 10 ? list.length - 10 : 0)) h.toJson()];
  }

  /// The day "make it longer" was last shown (tapped or dismissed), or null.
  int? get lastLongerOffer => (_j['longer_offer'] as num?)?.toInt();

  /// Short plan (advisor 17 Dec): "make it longer" offered at most once a
  /// week, one optional tap that can be dismissed. The rule itself lives in
  /// planner.dart (longerOffer); this is it for a short plan.
  bool longerOffer(int day) => planner.longerOffer(day, true, lastLongerOffer);

  void longerAnswered(int day, {required bool longer}) {
    _j['longer_offer'] = day;
    if (longer) _j['longer_day'] = day;
  }

  /// Today the student asked for the full plan (no short plan today).
  bool longerOn(int day) => (_j['longer_day'] as num?)?.toInt() == day;

  /// Today's answers (right / wrong, all sessions of the day) for the done
  /// line (spec 10.4). Only today's are kept.
  List<bool> answersOn(int day) {
    final a = _map(_j['ans']);
    if (a['day'] != day || a['r'] is! List) return const [];
    return [for (final x in a['r'] as List) x == 1];
  }

  void addAnswer(int day, bool correct) => _j['ans'] = {
    'day': day,
    'r': [for (final x in answersOn(day)) x ? 1 : 0, correct ? 1 : 0],
  };

  /// Focus credit log (spec 10.7): [day, module, seconds, 'p' plan | 'x' a bit more].
  /// The plan's entry is its PLANNED finish line (a student who stops early
  /// still rotates); each "bit more" adds 300 s. Kept: the last 40 study days.
  List<(int, int, double, String)> get focusLog => [
    for (final e in (_j['focus'] is List ? _j['focus'] as List : const []))
      if (e is List && e.length >= 4 && e[0] is num && e[1] is num && e[2] is num)
        ((e[0] as num).toInt(), (e[1] as num).toInt(), (e[2] as num).toDouble(), '${e[3]}'),
  ];

  void logFocus(int day, int module, double seconds, {bool extra = false}) =>
      extra ? _logFocus(day, [(module, seconds, 'x')], replacePlan: false) : logPlanFocus(day, {module: seconds});

  /// The plan's focus credit of [day] (planner.focusCredit: the finish line
  /// split over its 1 or 2 focus modules); replaces that day's plan entries.
  void logPlanFocus(int day, Map<int, double> credit) =>
      _logFocus(day, [for (final e in credit.entries) (e.key, e.value, 'p')], replacePlan: true);

  void _logFocus(int day, List<(int, double, String)> add, {required bool replacePlan}) {
    final list = [
      for (final e in focusLog)
        if (!replacePlan || !(e.$1 == day && e.$4 == 'p')) e, // one plan entry per day and focus module
      for (final a in add) (day, a.$1, a.$2, a.$3),
    ];
    final days = {for (final e in list) e.$1}.toList()..sort();
    final keep = days.length > 40 ? days.sublist(days.length - 40).toSet() : days.toSet();
    _j['focus'] = [
      for (final e in list)
        if (keep.contains(e.$1)) [e.$1, e.$2, e.$3, e.$4],
    ];
  }

  /// Focus credit per module over the last 14 PLANS (study days before
  /// [today]; spec 10.7), plus today's entries when [withToday] ("a bit more").
  Map<String, double> focusCredit(int today, {bool withToday = false}) {
    final log = focusLog;
    final before = {for (final e in log) if (e.$1 < today) e.$1}.toList()..sort();
    final days = (before.length > dayWindow ? before.sublist(before.length - dayWindow) : before).toSet();
    if (withToday) days.add(today);
    final out = <String, double>{};
    for (final e in log) {
      if (days.contains(e.$1)) out['${e.$2}'] = (out['${e.$2}'] ?? 0.0) + e.$3;
    }
    return out;
  }

  bool doneOn(int day) => _map(_j['done'])['day'] == day;
  void markDone(int day) => _j['done'] = {'day': day};

  int extrasOn(int day) => _map(_j['extras'])['day'] == day ? ((_map(_j['extras'])['n'] as num?)?.toInt() ?? 0) : 0;
  void addExtra(int day) => _j['extras'] = {'day': day, 'n': extrasOn(day) + 1};

  List<NoteLog> get notes => [
    for (final n in (_j['notes'] is List ? _j['notes'] as List : const [])) if (n is List && n.length >= 2) NoteLog.fromJson(n),
  ];
  void addNote(int day, String key, String? param) {
    final list = [...notes, NoteLog(day, key, param)];
    _j['notes'] = [for (final n in list.skip(list.length > 40 ? list.length - 40 : 0)) n.toJson()];
  }

  Map<String, McHistory> get mcHistory => {
    for (final e in _map(_j['mc']).entries) e.key: McHistory.fromJson(_map(e.value)),
  };
  void mcSeen(String mc, int day) {
    final h = mcHistory[mc] ?? const McHistory();
    final seen = [...h.seen.where((d) => d != day), day];
    _j['mc'] = {..._map(_j['mc']), mc: McHistory(seen: seen.length > 6 ? seen.sublist(seen.length - 6) : seen, rightSince: 0).toJson()};
  }

  void mcRight(String mc) {
    final h = mcHistory[mc];
    if (h == null) return;
    _j['mc'] = {..._map(_j['mc']), mc: McHistory(seen: h.seen, rightSince: h.rightSince + 1).toJson()};
  }

  /// The fair-game recap's promise: {day, module, skill}.
  ({int day, int module, String skill})? get promise {
    final p = _map(_j['promise']);
    if (p['day'] is! num || p['module'] is! num || p['skill'] is! String) return null;
    return (day: (p['day'] as num).toInt(), module: (p['module'] as num).toInt(), skill: p['skill'] as String);
  }

  set promise(({int day, int module, String skill})? p) =>
      _j['promise'] = p == null ? null : {'day': p.day, 'module': p.module, 'skill': p.skill};

  /// Placement: done / skipped / dismissed offer, and the last (year, month).
  bool get placementOffered => _map(_j['pl'])['offered'] == true;
  (int, int)? get placementYm {
    final ym = _map(_j['pl'])['ym'];
    return ym is List && ym.length == 2 ? ((ym[0] as num).toInt(), (ym[1] as num).toInt()) : null;
  }

  void placementDone(int day, (int, int) ym, Map<String, double> results) =>
      _j['pl'] = {'offered': true, 'day': day, 'ym': [ym.$1, ym.$2], 'results': results};
  void placementDismissed() => _j['pl'] = {..._map(_j['pl']), 'offered': true};

  /// The day's personal Daily 5 (indices into the file's list), kept so a closed app resumes the same 5.
  List<int>? daily5On(int day) {
    final d = _map(_j['d5']);
    if (d['day'] != day || d['idx'] is! List) return null;
    return [for (final i in d['idx'] as List) (i as num).toInt()];
  }

  void setDaily5(int day, List<int> idx) => _j['d5'] = {'day': day, 'idx': idx};
}

Future<BrainPlanState> readPlanState(AppDatabase db) async {
  final row = await (db.select(db.keyValues)..where((t) => t.name.equals(brainPlanStateKey))).getSingleOrNull();
  return BrainPlanState(_map(_decode(row?.value)));
}

Future<void> writePlanState(AppDatabase db, BrainPlanState s) => db
    .into(db.keyValues)
    .insertOnConflictUpdate(KeyValuesCompanion(name: const Value(brainPlanStateKey), value: Value(jsonEncode(s.toJson()))));

Future<Map<String, int>> readSeen(AppDatabase db, int moduleId) async {
  final row = await (db.select(db.keyValues)..where((t) => t.name.equals(brainSeenKey(moduleId)))).getSingleOrNull();
  return {for (final e in _map(_decode(row?.value)).entries) if (e.value is num) e.key: (e.value as num).toInt()};
}

Future<void> writeSeen(AppDatabase db, int moduleId, Map<String, int> seen, int today) => db.into(db.keyValues).insertOnConflictUpdate(
  KeyValuesCompanion(
    name: Value(brainSeenKey(moduleId)),
    // 60 days are enough for the tie-break "never / oldest seen first"
    value: Value(jsonEncode({for (final e in seen.entries) if (today - e.value <= 60) e.key: e.value})),
  ),
);

Future<void> putJson(AppDatabase db, String key, Object? value) => db
    .into(db.keyValues)
    .insertOnConflictUpdate(KeyValuesCompanion(name: Value(key), value: Value(jsonEncode(value))));

Future<Object?> getJson(AppDatabase db, String key) async =>
    _decode((await (db.select(db.keyValues)..where((t) => t.name.equals(key))).getSingleOrNull())?.value);

/// The JSON-safe copy of a module's inputs, for the background isolate.
Map<String, Object?> planInputJson({
  required BrainModuleData data,
  required Map<String, SkillRating> states,
  required Map<String, FsrsCard> cards,
  required int today,
  required Map<String, double> bacPoints,
  required int? bacDay,
  required Map<String, int> seen,
  required double speed,
}) => {
  'skills': [
    for (final s in data.skills)
      {'id': s.skill.id, 'chapter': s.skill.chapter, 'order': s.skill.order, 'prereqs': s.skill.prereqs, 'bac_priority': s.skill.bacPriority},
  ],
  'items': [
    for (final i in data.items)
      {'id': i.id, 'kind': i.kind, 'skill': i.skill, 'difficulty': i.difficulty, 'expected_time_s': i.expectedTimeS, 'mc': i.mc},
  ],
  'states': {for (final e in states.entries) e.key: [e.value.theta, e.value.n, e.value.lastDay]},
  'cards': {for (final e in cards.entries) e.key: e.value.toJson()},
  'today': today,
  'bac': bacPoints,
  'bac_day': bacDay,
  'seen': seen,
  'speed': speed,
};

PlanCtx planCtxFromJson(Map<String, Object?> j, {PlanParams params = planParams, double priorFallback = 0.0}) {
  final m = j.cast<String, dynamic>();
  return PlanCtx(
    skills: [
      for (final s in m['skills'] as List)
        PlanSkill(
          id: s['id'] as String,
          chapter: s['chapter'] as String?,
          order: (s['order'] as num?)?.toInt() ?? 0,
          prereqs: [for (final p in s['prereqs'] as List) p as String],
          bacPriority: s['bac_priority'] as String?,
        ),
    ],
    items: [
      for (final i in m['items'] as List)
        PlanItem(
          id: i['id'] as String,
          kind: i['kind'] as String,
          skill: i['skill'] as String?,
          difficulty: (i['difficulty'] as num?)?.toInt(),
          expectedTimeS: i['expected_time_s'] as num?,
          mc: {for (final e in _map(i['mc']).entries) e.key: '${e.value}'},
        ),
    ],
    states: {
      for (final e in _map(m['states']).entries)
        e.key: SkillRating(
          theta: ((e.value as List)[0] as num).toDouble(),
          n: ((e.value as List)[1] as num).toDouble(),
          lastDay: ((e.value as List)[2] as num).toInt(),
        ),
    },
    cards: {for (final e in _map(m['cards']).entries) e.key: FsrsCard.fromJson(_map(e.value))},
    today: (m['today'] as num).toInt(),
    bacPoints: {for (final e in _map(m['bac']).entries) e.key: (e.value as num).toDouble()},
    bacDay: (m['bac_day'] as num?)?.toInt(),
    itemLastSeen: {for (final e in _map(m['seen']).entries) e.key: (e.value as num).toInt()},
    speed: (m['speed'] as num?)?.toDouble() ?? 1.0,
    params: params,
    priorFallback: priorFallback,
  );
}

/// The skill ratings inside a [planInputJson] (for the stream prior, spec 10.7).
Map<String, SkillRating> planStatesFromJson(Map<String, Object?> j) => {
  for (final e in _map(j['states']).entries)
    e.key: SkillRating(
      theta: ((e.value as List)[0] as num).toDouble(),
      n: ((e.value as List)[1] as num).toDouble(),
      lastDay: ((e.value as List)[2] as num).toInt(),
    ),
};

Object? _decodeBytes(Uint8List b) => jsonDecode(utf8.decode(b));
