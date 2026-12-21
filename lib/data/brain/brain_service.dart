import 'dart:convert';

import 'package:drift/drift.dart';

import '../../brain/bac_cap.dart' show applyBacCap;
import '../../brain/box_migration.dart';
import '../../brain/elo.dart';
import '../../brain/fsrs.dart';
import '../../brain/skill_levels.dart';
import '../../brain/skill_state.dart';
import '../../core/logging/logger.dart';
import '../db/app_database.dart';

/// Brain V1 stage 1 on the phone (docs/claude/BRAIN_V1_DESIGN.md 3.1-3.3,
/// BRAIN_V1_SPEC.md): the Collector (brain_events), the Skill meter (Elo per
/// skill, one JSON per module in key_values `brain:skill:<module>`) and the
/// Memory engine (FSRS in brain_cards). Everything is a no-op while
/// [enabled] says off: the Leitner path and the outbox stay exactly as they
/// were. The maths is lib/brain (unchanged); this file only stores it.

/// Where an answer came from (design 3.1). Fair games count half (elo.dart).
abstract final class BrainSource {
  static const plan = 'plan';
  static const daily5 = 'daily5';
  static const reels = 'reels';
  static const game = 'game';
  static const nightBattle = 'night_battle';
  static const challenge = 'challenge';
  static const free = 'free';
}

/// One answer for the collector. Missing module / skill / difficulty /
/// ref are looked up from the stored question (V2 rows carry them).
class BrainAnswer {
  const BrainAnswer({
    required this.correct,
    required this.source,
    this.questionId,
    this.ref,
    this.moduleId,
    this.skillId,
    this.difficulty,
    this.timeMs,
    this.hintUsed = false,
  });

  final int? questionId;
  final String? ref;
  final int? moduleId;
  final String? skillId;
  final int? difficulty;
  final int? timeMs;
  final bool correct;
  final bool hintUsed;
  final String source;
}

/// What the stored content says about a question or a card.
class BrainItemInfo {
  const BrainItemInfo({this.moduleId, this.lessonId, this.skillId, this.difficulty, this.expectedTimeS, this.ref});

  final int? moduleId;
  final int? lessonId;
  final String? skillId;
  final int? difficulty;
  final num? expectedTimeS;
  final String? ref;
}

/// One skill of one module (inspector).
class BrainSkillView {
  const BrainSkillView(this.moduleId, this.skillId, this.rating);

  final int moduleId;
  final String skillId;
  final SkillRating rating;

  SkillLevel get level => levelOf(rating);
}

const brainSkillPrefix = 'brain:skill:';
const brainRevPrefix = 'brain:rev:';
const brainDirtyPrefix = 'brain:dirty:';
const brainMigratedKey = 'brain:migrated';
const brainRestoredKey = 'brain:restored';

/// The bac day the cards were last capped for (spec 3.2: a set / edited bac date re-caps every card once).
const brainBacCapKey = 'brain:bac_cap';

/// Events kept on the phone this long after they were uploaded.
const brainEventKeep = Duration(days: 30);

/// Soft cap: above it the oldest UPLOADED rows go first. Rows not uploaded
/// yet are kept (polish 4: never lost) unless the phone is nearly full
/// ([brainLowStorage]) or they are older than [brainEventMaxAge] (kl-brain
/// refuses lines older than 45 days anyway).
const brainEventMaxRows = 20000;
const brainLowStorage = 200 * 1024 * 1024;
const brainEventMaxAge = Duration(days: 60);

/// Again: the card comes back later the same day (not at once).
const brainAgainDelay = Duration(minutes: 10);

/// "q:5302" -> 5302 (a game item that is a lesson question); else null.
int? questionIdOfPoolId(String id) => id.startsWith('q:') ? int.tryParse(id.substring(2)) : null;

/// The local start of brain day [day] (DST-safe: the calendar does the maths).
DateTime brainDayStart(int day) => DateTime(2024, 1, 1 + day);

int? _intOf(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

String? _strOf(Object? v) {
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? null : s;
}

class Brain {
  Brain(
    this._db, {
    required bool Function() enabled,
    bool Function()? online,
    DateTime Function()? now,
    Fsrs? fsrs,
    int? Function()? bacDay,
  }) : _isOn = enabled,
       _online = online ?? (() => true),
       _now = now ?? DateTime.now,
       _fsrs = fsrs ?? Fsrs(),
       _bacDayOf = bacDay ?? (() => null);

  final AppDatabase _db;
  final bool Function() _isOn;
  final bool Function() _online;
  final DateTime Function() _now;
  final Fsrs _fsrs;
  final int? Function() _bacDayOf;

  /// The bac day (brain day of app_config.bac_date, an estimate), or null =
  /// no bac cap (spec 3.2). Read at every review: the date may be edited.
  int? get bacDay {
    try {
      return _bacDayOf();
    } catch (_) {
      return null;
    }
  }

  /// Read at every call: the switch can change while the app runs.
  bool get on {
    try {
      return _isOn();
    } catch (_) {
      return false;
    }
  }

  bool get _isOnline {
    try {
      return _online();
    } catch (_) {
      return true;
    }
  }

  // ---- content lookups -------------------------------------------------------

  Future<Map<String, dynamic>> _meta(int lessonId) async {
    final row = await (_db.select(_db.keyValues)..where((t) => t.name.equals('meta:$lessonId'))).getSingleOrNull();
    if (row == null) return const {};
    try {
      final v = jsonDecode(row.value);
      return v is Map ? v.cast<String, dynamic>() : const {};
    } on FormatException {
      return const {};
    }
  }

  BrainItemInfo _info(int moduleId, int lessonId, Object? meta) {
    final m = meta is Map ? meta : const {};
    final d = _intOf(m['difficulty']);
    return BrainItemInfo(
      moduleId: moduleId.abs(), // V2 rows live under -moduleId
      lessonId: lessonId,
      skillId: _strOf(m['skill_id']),
      difficulty: d != null && d >= 1 && d <= 3 ? d : null,
      expectedTimeS: m['expected_time_s'] is num ? m['expected_time_s'] as num : null,
      ref: _strOf(m['ref']),
    );
  }

  Future<BrainItemInfo?> questionInfo(int questionId) async {
    final q = await (_db.select(_db.questions)..where((t) => t.id.equals(questionId))).getSingleOrNull();
    if (q == null) return null;
    final meta = await _meta(q.lessonId);
    return _info(q.moduleId, q.lessonId, (meta['q'] is Map ? meta['q'] as Map : const {})['$questionId']);
  }

  Future<BrainItemInfo?> cardInfo(int cardId) async {
    final c = await (_db.select(_db.cards)..where((t) => t.id.equals(cardId))).getSingleOrNull();
    if (c == null) return null;
    final meta = await _meta(c.lessonId);
    return _info(c.moduleId, c.lessonId, (meta['c'] is Map ? meta['c'] as Map : const {})['$cardId']);
  }

  // ---- collector -------------------------------------------------------------

  Future<void> _event({
    required String kind,
    required String source,
    int? itemId,
    String? ref,
    int? moduleId,
    String? skillId,
    int? difficulty,
    int? timeMs,
    bool? correct,
    bool hintUsed = false,
    DateTime? at,
  }) async {
    final t = at ?? _now();
    await _db
        .into(_db.brainEvents)
        .insert(
          BrainEventsCompanion.insert(
            kind: kind,
            source: source,
            itemId: Value(itemId),
            ref: Value(ref),
            moduleId: Value(moduleId),
            skillId: Value(skillId),
            difficulty: Value(difficulty),
            timeMs: Value(timeMs == null || timeMs < 0 ? null : (timeMs > timeCapMs ? timeCapMs : timeMs)),
            correct: Value(correct),
            hintUsed: Value(hintUsed),
            offline: Value(!_isOnline),
            atMs: t.toUtc().millisecondsSinceEpoch,
            tzMin: Value(t.timeZoneOffset.inMinutes),
          ),
        );
  }

  /// One answer: an event, the skill's Elo (when the item has a skill), and
  /// for a wrong LESSON QUIZ answer ([quiz]) the missed-skill rule (spec 4.3).
  /// Never throws (the screen must not care).
  Future<void> answer(BrainAnswer a, {bool quiz = false}) async {
    if (!on) return;
    try {
      await _db.transaction(() => _answer(a, quiz: quiz));
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain answer');
    }
  }

  Future<void> answers(Iterable<BrainAnswer> list) async {
    if (!on) return;
    try {
      await _db.transaction(() async {
        for (final a in list) {
          await _answer(a);
        }
      });
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain answers');
    }
  }

  Future<void> _answer(BrainAnswer a, {bool quiz = false}) async {
    final now = _now();
    final info = a.questionId == null ? null : await questionInfo(a.questionId!);
    final module = a.moduleId ?? info?.moduleId;
    final skill = a.skillId ?? info?.skillId;
    final diff = a.difficulty ?? info?.difficulty;
    await _event(
      kind: 'answer',
      source: a.source,
      itemId: a.questionId,
      ref: a.ref ?? info?.ref,
      moduleId: module,
      skillId: skill,
      difficulty: diff,
      timeMs: a.timeMs,
      correct: a.correct,
      hintUsed: a.hintUsed,
      at: now,
    );
    // questions without a skill (V1 content, Night Battle, Daily 5 files): no Elo
    if (skill == null || module == null || module == 0) return;
    final today = brainDayOf(now);
    final skills = await skillStates(module);
    skills[skill] = applyAnswer(
      skills[skill] ?? const SkillRating(),
      difficulty: diff,
      correct: a.correct,
      hintUsed: a.hintUsed,
      source: a.source,
      day: today,
    );
    await _saveSkills(module, skills);
    if (quiz && !a.correct) await _pullSkill(module, skill, today);
    await _markDirty(module);
  }

  /// Stage 2: one answer inside a brain session (spec 9.10). The picker has
  /// already computed the new rating (hint-first rule 9.9), so it is stored
  /// as given; a wrong answer pulls the skill's cards (4.3). Never throws.
  Future<void> planAnswer({
    required int moduleId,
    required int questionId,
    required String skillId,
    required SkillRating rating,
    required bool correct,
    int? timeMs,
    bool hintUsed = false,
    int? difficulty,
    String? ref,
    String source = BrainSource.plan,
  }) async {
    if (!on) return;
    try {
      await _db.transaction(() async {
        final now = _now();
        await _event(
          kind: 'answer',
          source: source,
          itemId: questionId,
          ref: ref,
          moduleId: moduleId,
          skillId: skillId,
          difficulty: difficulty,
          timeMs: timeMs,
          correct: correct,
          hintUsed: hintUsed,
          at: now,
        );
        final skills = await skillStates(moduleId);
        skills[skillId] = rating;
        await _saveSkills(moduleId, skills);
        if (!correct) await _pullSkill(moduleId, skillId, brainDayOf(now));
        await _markDirty(moduleId);
      });
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain plan answer');
    }
  }

  /// Stage 2 placement (spec 11): the module's ratings replaced as a whole.
  Future<void> putSkillStates(int moduleId, Map<String, SkillRating> skills) async {
    if (!on) return;
    try {
      await _saveSkills(moduleId, skills);
      await _markDirty(moduleId);
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain put skills');
    }
  }

  /// A lesson opened in the reader.
  Future<void> view({required int lessonId, int? moduleId}) async {
    if (!on) return;
    try {
      await _event(kind: 'view', source: BrainSource.free, itemId: lessonId, moduleId: moduleId?.abs());
    } catch (error, stack) {
      appLog.error(error, stack, reason: 'brain view');
    }
  }

  // ---- skill meter -----------------------------------------------------------

  Future<({Map<String, SkillRating> skills, Map<String, Object?> extra})> _loadSkills(int moduleId) async {
    final json = await skillStateJson(moduleId);
    if (json == null) return (skills: <String, SkillRating>{}, extra: const <String, Object?>{});
    try {
      final d = decodeSkillState(json);
      return (skills: Map.of(d.skills), extra: d.extra);
    } catch (_) {
      return (skills: <String, SkillRating>{}, extra: const <String, Object?>{});
    }
  }

  Future<Map<String, SkillRating>> skillStates(int moduleId) async => (await _loadSkills(moduleId)).skills;

  /// The skill state JSON of [moduleId] as stored (spec 6), or null.
  Future<Map<String, Object?>?> skillStateJson(int moduleId) async {
    final row = await (_db.select(
      _db.keyValues,
    )..where((t) => t.name.equals('$brainSkillPrefix$moduleId'))).getSingleOrNull();
    if (row == null) return null;
    try {
      final v = jsonDecode(row.value);
      return v is Map ? v.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _saveSkills(int moduleId, Map<String, SkillRating> skills, {Map<String, Object?>? extra}) async {
    // other top-level keys (stage 2: pl, st) are kept as stored
    final json = encodeSkillState(skills, extra: extra ?? (await _loadSkills(moduleId)).extra);
    await _put('$brainSkillPrefix$moduleId', jsonEncode(json));
  }

  /// Restore / tests: replace a module's skill state with [json] (spec 6).
  Future<void> putSkillStateJson(int moduleId, Map<String, dynamic> json) async {
    final d = decodeSkillState(json); // throws on another version
    await _saveSkills(moduleId, d.skills, extra: d.extra);
  }

  Future<List<BrainSkillView>> allSkills() async {
    final rows = await (_db.select(_db.keyValues)..where((t) => t.name.like('$brainSkillPrefix%'))).get();
    final out = <BrainSkillView>[];
    for (final r in rows) {
      final m = int.tryParse(r.name.substring(brainSkillPrefix.length));
      if (m == null) continue;
      for (final e in (await skillStates(m)).entries) {
        out.add(BrainSkillView(m, e.key, e.value));
      }
    }
    out.sort((a, b) => a.moduleId != b.moduleId ? a.moduleId.compareTo(b.moduleId) : a.skillId.compareTo(b.skillId));
    return out;
  }

  // ---- memory engine (FSRS) --------------------------------------------------

  FsrsCard _fromRow(BrainCardRow r) => FsrsCard(
    id: r.cardId,
    s: r.stability,
    d: r.difficulty,
    due: r.due,
    last: r.last,
    reps: r.reps,
    lapses: r.lapses,
  );

  Future<void> _putCard(FsrsCard c, int moduleId, String? skillId) => _db
      .into(_db.brainCards)
      .insertOnConflictUpdate(
        BrainCardsCompanion.insert(
          cardId: Value(c.id),
          moduleId: moduleId,
          skillId: Value(skillId),
          stability: c.s,
          difficulty: c.d,
          due: c.due,
          last: c.last,
          reps: Value(c.reps),
          lapses: Value(c.lapses),
        ),
      );

  /// Spec 4.1 for one card_progress row (only reviewed rows move).
  FsrsCard? _migrateRow(CardProgressRow p, int today) {
    if (p.lastReviewedAt == null) return null;
    return migrateBox(
      cardId: p.cardId,
      box: p.box,
      dueDay: p.dueAt == null ? null : brainDayOf(p.dueAt!),
      lastDay: brainDayOf(p.lastReviewedAt!),
      today: today,
    );
  }

  /// The card review when the brain is on (called INSIDE ProgressRepository's
  /// transaction instead of leitnerNext): FSRS review, stored; returns the
  /// box (spec 4.2 write-back) and due time for card_progress.
  Future<({int box, DateTime dueAt})> reviewCard(
    int cardId, {
    required bool correct,
    required DateTime now,
    int? timeMs,
    String source = BrainSource.free,
  }) async {
    final today = brainDayOf(now);
    final info = await cardInfo(cardId);
    final module = info?.moduleId ?? 0;
    final skill = info?.skillId;
    final row = await (_db.select(_db.brainCards)..where((t) => t.cardId.equals(cardId))).getSingleOrNull();
    FsrsCard? card = row == null ? null : _fromRow(row);
    if (card == null) {
      final p = await (_db.select(_db.cardProgress)..where((t) => t.cardId.equals(cardId))).getSingleOrNull();
      if (p != null) card = _migrateRow(p, today);
    }
    final level = skill == null || module == 0
        ? SkillLevel.newSkill
        : levelOf((await skillStates(module))[skill]);
    final grade = gradeFromAnswer(
      correct: correct,
      hintUsed: false,
      timeMs: timeMs,
      expectedTimeS: info?.expectedTimeS,
      level: level,
    );
    // bac cap + spread (spec 3.2, advisor 17 Dec): Hard / Good / Easy due days
    // never after bac - 14; no bac date = no cap. Again stays due today: the
    // picker shows it in the NEXT session (never twice in one).
    final r = _fsrs.review(card, grade, today, cardId: cardId, bacDay: bacDay);
    await _putCard(r.card, module, skill);
    await _event(
      kind: 'review',
      source: source,
      itemId: cardId,
      ref: info?.ref,
      moduleId: module == 0 ? null : module,
      skillId: skill,
      timeMs: timeMs,
      correct: correct,
      at: now,
    );
    if (module != 0) await _markDirty(module);
    return (
      box: boxFromInterval(r.interval),
      dueAt: r.interval <= 0 ? now.add(brainAgainDelay) : brainDayStart(r.card.due),
    );
  }

  /// Spec 4.3: a wrong quiz answer on [skill] brings that skill's reviewed
  /// cards due after tomorrow back tomorrow (card_progress follows, box kept).
  Future<void> _pullSkill(int moduleId, String skill, int today) async {
    final rows = await (_db.select(
      _db.brainCards,
    )..where((t) => t.moduleId.equals(moduleId) & t.skillId.equals(skill))).get();
    if (rows.isEmpty) return;
    final cards = [for (final r in rows) _fromRow(r)];
    final pulled = pullSkillCards(cards, {for (final r in rows) r.cardId: skill}, skill, today);
    if (pulled.changed.isEmpty) return;
    final dueAt = brainDayStart(today + 1);
    for (final id in pulled.changed) {
      await (_db.update(_db.brainCards)..where((t) => t.cardId.equals(id))).write(
        BrainCardsCompanion(due: Value(today + 1)),
      );
      await (_db.update(_db.cardProgress)..where((t) => t.cardId.equals(id))).write(
        CardProgressCompanion(dueAt: Value(dueAt)),
      );
    }
  }

  /// One-time move (spec 4.1) of every reviewed card_progress row that has
  /// no FSRS state yet. Returns how many moved. Runs once (flag), then cards
  /// that arrive later move on their first review.
  Future<int> ensureMigrated() async {
    if (!on) return 0;
    if (await _get(brainMigratedKey) != null) return 0;
    var moved = 0;
    await _db.transaction(() async {
      final today = brainDayOf(_now());
      final done = {
        for (final r in await (_db.selectOnly(_db.brainCards)..addColumns([_db.brainCards.cardId])).get())
          r.read(_db.brainCards.cardId)!,
      };
      final metaCache = <int, Map<String, dynamic>>{};
      for (final p in await _db.select(_db.cardProgress).get()) {
        if (done.contains(p.cardId)) continue;
        final card = _migrateRow(p, today);
        if (card == null) continue;
        final c = await (_db.select(_db.cards)..where((t) => t.id.equals(p.cardId))).getSingleOrNull();
        BrainItemInfo? info;
        if (c != null) {
          final meta = metaCache[c.lessonId] ??= await _meta(c.lessonId);
          info = _info(c.moduleId, c.lessonId, (meta['c'] is Map ? meta['c'] as Map : const {})['${p.cardId}']);
        }
        final module = info?.moduleId ?? 0;
        await _putCard(card, module, info?.skillId);
        if (module != 0) await _markDirty(module);
        moved++;
      }
      await _put(brainMigratedKey, '${_now().toUtc().toIso8601String()} $moved');
    });
    return moved;
  }

  /// Spec 3.2: the bac date was set or edited (or seen for the first time):
  /// every card due after the new cap day moves into the spread window (only
  /// earlier, never later), card_progress follows. Once per bac day. Returns
  /// how many cards moved.
  Future<int> recapForBac() async {
    if (!on) return 0;
    final day = bacDay;
    final mark = day == null ? 'none' : '$day';
    if (await _get(brainBacCapKey) == mark) return 0;
    var moved = 0;
    await _db.transaction(() async {
      if (day != null) {
        final rows = await _db.select(_db.brainCards).get();
        final moduleOf = {for (final r in rows) r.cardId: r.moduleId};
        final res = applyBacCap([for (final r in rows) _fromRow(r)], brainDayOf(_now()), day);
        final byId = {for (final c in res.cards) c.id: c};
        for (final id in res.changed) {
          final due = byId[id]!.due;
          await (_db.update(_db.brainCards)..where((t) => t.cardId.equals(id))).write(BrainCardsCompanion(due: Value(due)));
          await (_db.update(_db.cardProgress)..where((t) => t.cardId.equals(id))).write(
            CardProgressCompanion(dueAt: Value(brainDayStart(due))),
          );
          final m = moduleOf[id] ?? 0;
          if (m != 0) await _markDirty(m);
        }
        moved = res.changed.length;
      }
      await _put(brainBacCapKey, mark);
    });
    return moved;
  }

  Future<List<FsrsCard>> moduleCards(int moduleId) async => [
    for (final r in await (_db.select(_db.brainCards)
          ..where((t) => t.moduleId.equals(moduleId))
          ..orderBy([(t) => OrderingTerm.asc(t.cardId)]))
        .get())
      _fromRow(r),
  ];

  /// Restore: merge [cards] of [moduleId] (a card is replaced only by one
  /// reviewed later), and point card_progress at the FSRS due day.
  Future<int> mergeCards(int moduleId, List<FsrsCard> cards) async {
    var n = 0;
    await _db.transaction(() async {
      for (final c in cards) {
        final old = await (_db.select(_db.brainCards)..where((t) => t.cardId.equals(c.id))).getSingleOrNull();
        if (old != null && old.last >= c.last) continue;
        final info = await cardInfo(c.id);
        await _putCard(c, moduleId, info?.skillId ?? old?.skillId);
        final p = await (_db.select(_db.cardProgress)..where((t) => t.cardId.equals(c.id))).getSingleOrNull();
        await _db
            .into(_db.cardProgress)
            .insertOnConflictUpdate(
              CardProgressCompanion(
                cardId: Value(c.id),
                box: Value(boxFromInterval(c.due - c.last)),
                dueAt: Value(brainDayStart(c.due)),
                lastReviewedAt: Value(p?.lastReviewedAt ?? brainDayStart(c.last)),
              ),
            );
        n++;
      }
    });
    return n;
  }

  /// Inspector: (due by today, total) FSRS cards.
  Future<({int due, int total})> cardCounts() async {
    final today = brainDayOf(_now());
    final all = await _db.select(_db.brainCards).get();
    return (due: all.where((c) => c.due <= today).length, total: all.length);
  }

  // ---- backup bookkeeping ----------------------------------------------------

  Future<String?> _get(String key) async =>
      (await (_db.select(_db.keyValues)..where((t) => t.name.equals(key))).getSingleOrNull())?.value;

  Future<void> _put(String key, String value) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(KeyValuesCompanion(name: Value(key), value: Value(value)));

  Future<void> _markDirty(int moduleId) => _put('$brainDirtyPrefix$moduleId', '1');

  Future<Set<int>> dirtyModules() async => {
    for (final r in await (_db.select(_db.keyValues)..where((t) => t.name.like('$brainDirtyPrefix%'))).get())
      ?int.tryParse(r.name.substring(brainDirtyPrefix.length)),
  };

  Future<void> clearDirty(int moduleId) =>
      (_db.delete(_db.keyValues)..where((t) => t.name.equals('$brainDirtyPrefix$moduleId'))).go();

  Future<int> rev(int moduleId) async => int.tryParse(await _get('$brainRevPrefix$moduleId') ?? '') ?? 0;

  Future<void> setRev(int moduleId, int rev) => _put('$brainRevPrefix$moduleId', '$rev');

  Future<bool> flag(String key) async => await _get(key) != null;

  Future<void> setFlag(String key, String value) => _put(key, value);

  // ---- events (uploader, inspector) -----------------------------------------

  Future<List<BrainEventRow>> unsent({int limit = 500}) => (_db.select(_db.brainEvents)
        ..where((t) => t.uploaded.equals(false))
        ..orderBy([(t) => OrderingTerm.asc(t.id)])
        ..limit(limit))
      .get();

  Future<void> markUploaded(Iterable<int> ids) async {
    final list = ids.toList();
    for (var i = 0; i < list.length; i += 500) {
      final part = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      await (_db.update(_db.brainEvents)..where((t) => t.id.isIn(part))).write(
        const BrainEventsCompanion(uploaded: Value(true)),
      );
    }
  }

  /// Uploaded events older than 30 days go; and never more than
  /// [brainEventMaxRows] rows. Works while the switch is off too (it only
  /// deletes brain rows).
  Future<int> prune({int? freeBytes}) async {
    final cut = _now().subtract(brainEventKeep).toUtc().millisecondsSinceEpoch;
    var n = await (_db.delete(
      _db.brainEvents,
    )..where((t) => t.uploaded.equals(true) & t.atMs.isSmallerThanValue(cut))).go();
    // never sent and too old for the server (it refuses > 45 days): useless
    final tooOld = _now().subtract(brainEventMaxAge).toUtc().millisecondsSinceEpoch;
    n += await (_db.delete(_db.brainEvents)..where((t) => t.atMs.isSmallerThanValue(tooOld))).go();
    var count = await _db.brainEvents.count().getSingle();
    if (count > brainEventMaxRows) {
      // 1) the oldest rows that are already on the server
      final gone = await _db.customUpdate(
        'DELETE FROM brain_events WHERE id IN '
        '(SELECT id FROM brain_events WHERE uploaded = 1 ORDER BY id ASC LIMIT ?)',
        variables: [Variable.withInt(count - brainEventMaxRows)],
        updates: {_db.brainEvents},
        updateKind: UpdateKind.delete,
      );
      n += gone;
      count -= gone;
    }
    if (count > brainEventMaxRows && freeBytes != null && freeBytes < brainLowStorage) {
      // 2) only when the phone is nearly full: the oldest unsent rows too
      final gone = await _db.customUpdate(
        'DELETE FROM brain_events WHERE id IN '
        '(SELECT id FROM brain_events ORDER BY id ASC LIMIT ?)',
        variables: [Variable.withInt(count - brainEventMaxRows)],
        updates: {_db.brainEvents},
        updateKind: UpdateKind.delete,
      );
      appLog.warn('brain: phone nearly full, $gone unsent events dropped');
      n += gone;
    }
    return n;
  }

  Future<List<BrainEventRow>> lastEvents({int limit = 200}) => (_db.select(_db.brainEvents)
        ..orderBy([(t) => OrderingTerm.desc(t.id)])
        ..limit(limit))
      .get();

  Future<({int total, int unsent})> eventCounts() async {
    final total = await _db.brainEvents.count().getSingle();
    final unsent = await _db.brainEvents.count(where: (t) => t.uploaded.equals(false)).getSingle();
    return (total: total, unsent: unsent);
  }
}
