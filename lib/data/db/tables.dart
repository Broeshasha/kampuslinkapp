import 'package:drift/drift.dart';

/// Local schema v1 (MASTER_PLAN 7.2). Per-language content is stored as JSON
/// text ({lang: {...}}) exactly as the bundle sends it; screens decode it.

@DataClassName('ModuleRow')
class Modules extends Table {
  IntColumn get id => integer()();
  TextColumn get name => text()();
  IntColumn get semester => integer().nullable()();
  TextColumn get ueCategory => text().nullable()();
  TextColumn get academicYear => text().nullable()();
  IntColumn get serverVersion => integer().withDefault(const Constant(0))();
  IntColumn get localVersion => integer().withDefault(const Constant(0))();
  IntColumn get lessonCount => integer().withDefault(const Constant(0))();
  IntColumn get lessonsDone => integer().withDefault(const Constant(0))();
  IntColumn get resourceCount => integer().withDefault(const Constant(0))();
  TextColumn get languages => text().withDefault(const Constant(''))();
  DateTimeColumn get downloadedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('LessonRow')
class Lessons extends Table {
  IntColumn get id => integer()();
  IntColumn get moduleId => integer()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get sourceLang => text().nullable()();
  TextColumn get unitJson => text().nullable()();
  IntColumn get estimatedMinutes => integer().nullable()();
  TextColumn get i18nJson => text()();
  TextColumn get resourceLinksJson =>
      text().withDefault(const Constant('[]'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CardRow')
class Cards extends Table {
  IntColumn get id => integer()();
  IntColumn get lessonId => integer()();
  IntColumn get moduleId => integer()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get i18nJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('QuestionRow')
class Questions extends Table {
  IntColumn get id => integer()();
  IntColumn get lessonId => integer()();
  IntColumn get moduleId => integer()();
  TextColumn get kind => text()();
  IntColumn get correctIndex => integer()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get i18nJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ResourceRow')
class Resources extends Table {
  IntColumn get id => integer()();
  IntColumn get moduleId => integer()();
  TextColumn get type => text()();
  TextColumn get format => text().nullable()();
  TextColumn get title => text()();
  TextColumn get fileUrlsJson => text().withDefault(const Constant('[]'))();
  TextColumn get trustLabel => text().nullable()();
  IntColumn get sizeBytes => integer().nullable()();
  TextColumn get origin => text().nullable()();
  DateTimeColumn get createdAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('GlossaryRow')
class GlossaryEntries extends Table {
  IntColumn get id => integer()();
  IntColumn get moduleId => integer()();
  TextColumn get fr => text().nullable()();
  TextColumn get ar => text().nullable()();
  TextColumn get en => text().nullable()();
  TextColumn get definitionJson => text().withDefault(const Constant('{}'))();
  TextColumn get note => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CardProgressRow')
class CardProgress extends Table {
  IntColumn get cardId => integer()();
  IntColumn get box => integer().withDefault(const Constant(1))();
  DateTimeColumn get dueAt => dateTime().nullable()();
  DateTimeColumn get lastReviewedAt => dateTime().nullable()();
  BoolColumn get liked => boolean().withDefault(const Constant(false))();
  BoolColumn get saved => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {cardId};
}

@DataClassName('LessonProgressRow')
class LessonProgress extends Table {
  IntColumn get lessonId => integer()();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();
  IntColumn get score => integer().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {lessonId};
}

@DataClassName('ReadingPositionRow')
class ReadingPositions extends Table {
  IntColumn get lessonId => integer()();
  TextColumn get blockId => text()();
  RealColumn get progress => real()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {lessonId};
}

@DataClassName('StudyDayRow')
class StudyDays extends Table {
  TextColumn get day => text()();
  IntColumn get seconds => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {day};
}

/// Every write that must reach the server waits here first (MASTER_PLAN 7.5).
@DataClassName('OutboxRow')
class Outbox extends Table {
  TextColumn get opId => text()();
  IntColumn get seq => integer()();
  TextColumn get kind => text()();
  TextColumn get payloadJson => text()();
  TextColumn get replaceKey => text().nullable()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get nextAttemptAt => dateTime()();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {opId};
}

@DataClassName('KeyValueRow')
class KeyValues extends Table {
  TextColumn get name => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {name};
}

/// B15 (schema v2): what the phone remembers about each Home post. Was ONE
/// big JSON value in key_values ('feed_seen', up to 3000 entries) rewritten
/// on every swipe; now one small row per post.
@DataClassName('FeedSeenRow')
class FeedSeenEntries extends Table {
  TextColumn get postKey => text()();
  IntColumn get lastMs => integer()();
  IntColumn get times => integer().withDefault(const Constant(1))();
  IntColumn get today => integer().withDefault(const Constant(1))();
  TextColumn get outcome => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {postKey};
}

/// Brain V1 (schema v3, docs/claude/BRAIN_V1_DESIGN.md 3.1): one small row per
/// answer / review / lesson view, written only while the brain switch is on.
/// Uploaded in batches to kl-brain, then deleted 30 days later.
@DataClassName('BrainEventRow')
class BrainEvents extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// answer / review / view / hint
  TextColumn get kind => text()();

  /// Question or card id (lesson id for a view); null when the item has none.
  IntColumn get itemId => integer().nullable()();

  /// V2 ref of the item, or another stable id (pool id, nb:game:index).
  TextColumn get ref => text().nullable()();
  IntColumn get moduleId => integer().nullable()();
  TextColumn get skillId => text().nullable()();
  IntColumn get difficulty => integer().nullable()();

  /// From showing the item to the answer, capped at 10 minutes.
  IntColumn get timeMs => integer().nullable()();
  BoolColumn get correct => boolean().nullable()();
  BoolColumn get hintUsed => boolean().withDefault(const Constant(false))();
  BoolColumn get offline => boolean().withDefault(const Constant(false))();

  /// plan / daily5 / reels / game / night_battle / challenge / free
  TextColumn get source => text()();

  /// Phone time (ms since epoch, UTC) + the phone's timezone offset (minutes).
  IntColumn get atMs => integer()();
  IntColumn get tzMin => integer().withDefault(const Constant(0))();
  BoolColumn get uploaded => boolean().withDefault(const Constant(false))();
}

/// Brain V1 (schema v3): the FSRS memory of one card (docs/claude/BRAIN_V1_SPEC.md
/// section 3). Days are brain days. card_progress keeps its box + due_at (the
/// box is written back from the FSRS interval for old app versions).
@DataClassName('BrainCardRow')
class BrainCards extends Table {
  IntColumn get cardId => integer()();

  /// The real module id (V2 rows are stored under -moduleId; here it is +).
  IntColumn get moduleId => integer()();
  TextColumn get skillId => text().nullable()();
  RealColumn get stability => real()();
  RealColumn get difficulty => real()();
  IntColumn get due => integer()();
  IntColumn get last => integer()();
  IntColumn get reps => integer().withDefault(const Constant(0))();
  IntColumn get lapses => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {cardId};
}
