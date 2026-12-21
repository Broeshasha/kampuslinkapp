import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../content/content_providers.dart' show cdnPathsKey;
import '../content/content_source.dart' show cdnPathFrom, CdnError;
import '../providers.dart';
import '../sync/sync_controller.dart' show syncControllerProvider;
import 'duel_pool.dart';
import 'game_progress.dart';
import 'play_question.dart';
import 'world_builder.dart';
import '../../core/connectivity/net_health.dart';

/// Pools from Cloudflare only (manifest path from the last app_open).
final duelPoolStoreProvider = Provider<DuelPoolStore>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  final client = http.Client();
  ref.onDispose(client.close);
  return DuelPoolStore(
    db: ref.watch(appDatabaseProvider),
    get: (url) async {
      final r = await NetHealth.instance.guard(() {
        NetHealth.instance.skipIfNoData();
        return client.get(url).timeout(const Duration(seconds: 12));
      });
      if (r.statusCode != 200) throw CdnError('HTTP ${r.statusCode}');
      return Uint8List.fromList(r.bodyBytes);
    },
    manifestPath: (id) => cdnPathFrom(prefs.getString(cdnPathsKey), id),
  );
});

final gameProgressProvider = Provider<GameProgress>(
  (ref) => GameProgress(ref.watch(sharedPrefsProvider)),
);

/// Bumped after every saved game: maps and the Continue card re-read.
final gameProgressTickProvider = NotifierProvider<GameProgressTick, int>(
  GameProgressTick.new,
);

class GameProgressTick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// Everything the Play tab of one module needs, built on the phone from
/// the reviewed duel pools + the lessons stored (no server job).
class GameModule {
  const GameModule({
    required this.moduleId,
    required this.worlds,
    required this.resolver,
    required this.studied,
    required this.lessonsByChapter,
    this.poolsStored = false,
    this.pathKnown = true,
    this.emptyReason = GamesEmpty.none,
  });

  /// Why there are no worlds (none = there are worlds).
  final GamesEmpty emptyReason;

  GameModule withReason(GamesEmpty r) => GameModule(
    moduleId: moduleId,
    worlds: worlds,
    resolver: resolver,
    studied: studied,
    lessonsByChapter: lessonsByChapter,
    poolsStored: poolsStored,
    pathKnown: pathKnown,
    emptyReason: worlds.isEmpty ? r : GamesEmpty.none,
  );

  final int moduleId;

  /// A published CDN manifest was known when this was built. false = the
  /// subject is not published (draft) or app_open has not said it yet:
  /// «coming soon», and the Play tab checks again when it is known.
  final bool pathKnown;

  /// The phone has this module's duel pools (an empty map then means "no
  /// game content yet", not "never downloaded").
  final bool poolsStored;

  /// One world per chapter that has a reviewed pool, in chapter order.
  final List<World> worlds;
  final PoolResolver resolver;

  /// Chapters with at least one lesson read to the end.
  final Set<String> studied;
  final Map<String, List<int>> lessonsByChapter;

  bool get isEmpty => worlds.isEmpty;

  World? world(String chapterRef) =>
      worlds.where((w) => w.chapterRef == chapterRef).firstOrNull;

  /// A world is open when it is the first one, when one of its lessons was
  /// read, or when the world before has 5 levels with a star.
  bool unlocked(int index, GameProgress p) {
    if (index <= 0) return true;
    final w = worlds[index];
    if (studied.contains(w.chapterRef)) return true;
    final before = p.world(moduleId, worlds[index - 1].chapterRef);
    return before.values.where((r) => r.stars > 0).length >= 5;
  }

  /// The first world after world 1 that is open but not played yet (Home
  /// "New world" slide); null when there is none.
  int? newlyOpenedIndex(GameProgress p) {
    for (var i = 1; i < worlds.length; i++) {
      if (!unlocked(i, p)) continue;
      final played = p.world(moduleId, worlds[i].chapterRef).values.any((r) => r.plays > 0);
      if (!played) return i;
    }
    return null;
  }

  /// The world + map level a lesson's game counts for: lesson i of the k
  /// lessons of its chapter -> level 1..9 (the boss stays the bac).
  ({String chapterRef, int level})? levelOfLesson(int lessonId) {
    for (final e in lessonsByChapter.entries) {
      final i = e.value.indexOf(lessonId);
      if (i < 0) continue;
      final k = e.value.length;
      return (chapterRef: e.key, level: 1 + (i * 9 ~/ (k == 0 ? 1 : k)).clamp(0, 8));
    }
    return null;
  }
}

/// Builds the worlds of one module. Uses the stored pools at once; when
/// none are stored yet it downloads them first (online), and it refreshes
/// them in the background when the content was republished.
Future<GameModule> buildGameModule({
  required int moduleId,
  required String lang,
  required ModulePools pools,
  required PoolResolver resolver,
  required Set<int> lessonsDone,
  required int seed,
  bool pathKnown = true,
}) async {
  final lessonsByChapter = <String, List<int>>{};
  final studied = <String>{};
  for (final l in resolver.lessons) {
    final ref = resolver.chapterOf(l);
    if (ref.isEmpty) continue;
    lessonsByChapter.putIfAbsent(ref, () => []).add(l.id);
    if (lessonsDone.contains(l.id)) studied.add(ref);
  }
  final worlds = <World>[];
  for (final e in pools.chapters.entries) {
    final qs = [
      for (final entry in e.value) ?resolver.resolve(entry, lang),
    ];
    // a world needs enough real questions for its levels
    if (qs.length < 10) continue;
    final info = resolver.chapterInfo(e.key, lang);
    worlds.add(
      buildWorld(
        chapterRef: e.key,
        number: info.number ?? worlds.length + 1,
        title: info.title,
        questions: qs,
        seed: seed,
      ),
    );
  }
  worlds.sort((a, b) => a.number.compareTo(b.number));
  return GameModule(
    moduleId: moduleId,
    poolsStored: !pools.isEmpty,
    pathKnown: pathKnown,
    worlds: worlds,
    resolver: resolver,
    studied: studied,
    lessonsByChapter: lessonsByChapter,
  );
}

/// Why the Play tab of a subject has no worlds (games audit 9 Dec, E).
/// Only [noGameQuestions] and [notPublished] are «coming soon».
enum GamesEmpty {
  /// There are worlds.
  none,

  /// The subject's lessons are downloading now (progress on screen).
  lessonsDownloading,

  /// No lessons on the phone, or their download stopped half way.
  noLessons,

  /// No game files stored and no internet.
  offline,

  /// The game files are downloading now.
  poolsDownloading,

  /// The game files failed (Retry).
  poolsFailed,

  /// The manifest has no game questions (or none can be played).
  noGameQuestions,

  /// No published files for this student (a draft subject).
  notPublished,
}

/// The lessons of one module on the phone.
enum LessonsPhase { complete, downloading, incomplete }

/// Downloading = this module is being downloaded now, or a sync pass is
/// running and the module is not complete yet (waiting its turn).
LessonsPhase lessonsPhase({required bool busy, required bool running, required bool incomplete}) {
  if (busy || (running && incomplete)) return LessonsPhase.downloading;
  return incomplete ? LessonsPhase.incomplete : LessonsPhase.complete;
}

/// The one place that decides what the Play tab says when a subject has
/// no worlds.
GamesEmpty gamesEmptyReason({
  required LessonsPhase lessons,
  required bool hasLessons,
  required PoolStatus pools,
  required bool poolsStored,
  required bool online,
}) {
  if (lessons == LessonsPhase.downloading) return GamesEmpty.lessonsDownloading;
  if (pools == PoolStatus.noPath) return GamesEmpty.notPublished;
  if (!hasLessons) return GamesEmpty.noLessons;
  if (!poolsStored) {
    return switch (pools) {
      PoolStatus.downloading => GamesEmpty.poolsDownloading,
      PoolStatus.noGames => GamesEmpty.noGameQuestions,
      _ => online ? GamesEmpty.poolsFailed : GamesEmpty.offline,
    };
  }
  // pools stored, but no chapter has 10 questions that can be played
  if (lessons == LessonsPhase.incomplete) return GamesEmpty.noLessons;
  if (pools == PoolStatus.downloading) return GamesEmpty.poolsDownloading;
  if (pools == PoolStatus.partial) {
    return online ? GamesEmpty.poolsFailed : GamesEmpty.offline;
  }
  return GamesEmpty.noGameQuestions;
}

/// How long the first open waits for the game files before it shows
/// «getting the games ready» (the download goes on; the worlds come when
/// it ends).
const firstPoolWait = Duration(seconds: 8);

/// [firstPoolWait], shorter in tests.
final firstPoolWaitProvider = Provider<Duration>((ref) => firstPoolWait);

/// No silent automatic retry (Riverpod 3 retries a failed provider up to
/// 10 times while the screen shows "loading"): a failure is shown at once
/// with «Try again» (founder, build 15: the English Play tab only spun).
///
/// 9 Dec (games audit A, B): rebuilt when the subject's lessons finish
/// downloading, and when game files that came late are stored. Never
/// polls.
final gameModuleProvider = FutureProvider.family<GameModule, (int, String)>(retry: (_, _) => null, (
  ref,
  key,
) async {
  final (moduleId, lang) = key;
  final db = ref.watch(appDatabaseProvider);
  final store = ref.watch(duelPoolStoreProvider);
  final progress = ref.watch(gameProgressProvider);
  // the subject's download starts / ends (and a sync pass starts / ends):
  // build again, so lessons that landed make their worlds (audit A)
  final sync = ref.watch(
    syncControllerProvider.select((s) => (busy: s.downloading.contains(moduleId), running: s.running)),
  );
  final online = ref.read(isOnlineProvider);
  final wait = ref.read(firstPoolWaitProvider);
  void rebuildAfter(Future<bool> job, {bool always = false}) => unawaited(
    job.then((changed) {
      if ((changed || always) && ref.mounted) ref.invalidateSelf();
    }),
  );
  var pools = await store.cached(moduleId);
  if (pools.isEmpty) {
    if (store.mayRefresh(moduleId)) {
      final job = store.refresh(moduleId);
      final got = await job.then<bool?>((v) => v).timeout(wait, onTimeout: () => null);
      if (got == null) {
        // slow: show «getting the games ready» now, the worlds (or the
        // failure) when the download ends
        rebuildAfter(job, always: true);
      } else if (got) {
        pools = await store.cached(moduleId);
      }
    }
  } else if (store.mayRefresh(moduleId)) {
    // republished content, or chapter files that failed last time
    rebuildAfter(store.refresh(moduleId));
  }
  final resolver = await PoolResolver.load(db, moduleId);
  final done = await (db.select(
    db.lessonProgress,
  )..where((t) => t.completed.equals(true))).get();
  final row = await (db.select(db.modules)..where((t) => t.id.equals(moduleId))).getSingleOrNull();
  final module = await buildGameModule(
    moduleId: moduleId,
    lang: lang,
    pools: pools,
    resolver: resolver,
    lessonsDone: {for (final r in done) r.lessonId},
    seed: progress.seed,
    pathKnown: store.hasPath(moduleId),
  );
  return module.withReason(
    gamesEmptyReason(
      lessons: lessonsPhase(
        busy: sync.busy,
        running: sync.running,
        incomplete: row != null && row.serverVersion > row.localVersion,
      ),
      hasLessons: resolver.lessons.isNotEmpty,
      pools: store.status(moduleId),
      poolsStored: !pools.isEmpty,
      online: online,
    ),
  );
});

/// Flash cards stored for a lesson (the episode top card).
final lessonCardCountProvider = FutureProvider.family<int, int>((ref, lessonId) async {
  final db = ref.watch(appDatabaseProvider);
  final rows = await (db.select(db.cards)..where((t) => t.lessonId.equals(lessonId))).get();
  return rows.length;
});

/// The last level played (Home «Continue» card); re-read after each game.
final lastPlayedProvider = Provider<LastPlayed?>((ref) {
  ref.watch(gameProgressTickProvider);
  return ref.watch(gameProgressProvider).last;
});
