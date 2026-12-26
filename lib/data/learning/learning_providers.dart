import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/auth/auth_repository.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/logging/logger.dart';
import '../brain/brain_providers.dart' show brainProvider;
import '../clips/clip_providers.dart' show clipCountsProvider;
import '../lessons/lesson_repository.dart';
import '../profile/study_level.dart';
import '../providers.dart';
import '../remote/kampus_api.dart';
import '../sync/sync_controller.dart';
import 'feed_repository.dart';
import 'quiz_repository.dart';

final feedRepositoryProvider = Provider<FeedRepository>(
  (ref) => FeedRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(outboxRepositoryProvider),
  ),
);

final quizRepositoryProvider = Provider<QuizRepository>(
  (ref) => QuizRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(outboxRepositoryProvider),
    ref.watch(progressRepositoryProvider),
    brain: ref.watch(brainProvider),
    clips: () => ref.read(clipCountsProvider),
  ),
);

/// The per-student seed of the shuffled answer options (option_order.dart):
/// the same order in the quiz, the Brain session, the reels...
final optionSeedProvider = Provider<String>(
  (ref) => ref.watch(authControllerProvider.select((a) => a.userId)) ?? '',
);

/// Changes only when a module's downloaded content changes (not on every
/// sync), so the feed does not reshuffle under the student's finger.
final downloadedKeyProvider = Provider<String>(
  (ref) => switch (ref.watch(visibleModulesProvider)) {
    AsyncData(:final value) => [
      for (final m in value)
        if (m.localVersion > 0) '${m.id}:${m.localVersion}',
    ].join(','),
    _ => '',
  },
);

class FeedAhead extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool ahead}) => state = ahead;
}

/// false = due + new cards; true = "practise ahead" (not due yet).
final feedAheadProvider = NotifierProvider<FeedAhead, bool>(FeedAhead.new);

/// The feed is loaded once (and again when downloads change or on
/// "check again"); answering a card never reorders the open list.
final feedProvider = FutureProvider<List<FeedCard>>((ref) async {
  if (!ref.watch(isSignedInProvider)) return const <FeedCard>[];
  ref.watch(downloadedKeyProvider);
  return ref
      .watch(feedRepositoryProvider)
      .feed(ahead: ref.watch(feedAheadProvider));
});

final nextDueProvider = FutureProvider<DateTime?>((ref) async {
  if (!ref.watch(isSignedInProvider)) return null;
  ref.watch(feedProvider);
  return ref.watch(feedRepositoryProvider).nextDueAt();
});

final studyDaysProvider = StreamProvider<Map<String, int>>((ref) {
  if (!ref.watch(isSignedInProvider)) return Stream.value(const {});
  return ref.watch(feedRepositoryProvider).watchStudyDays();
});

/// Unfinished lessons of the CURRENT semester only (WP17-A, A3).
final continueProvider = StreamProvider<List<ContinueItem>>((ref) {
  if (!ref.watch(isSignedInProvider)) return Stream.value(const []);
  final semester = ref.watch(currentSemesterProvider);
  return ref
      .watch(feedRepositoryProvider)
      .watchContinue()
      .map(
        (items) => [
          for (final i in items)
            if (inSemester(i.module, semester)) i,
        ],
      );
});

const _statsKey = 'server_stats';

const _statsKeys = [
  'xp',
  'current_streak',
  'longest_streak',
  'study_goal_minutes',
  'username',
  'university_name',
  'speciality_name',
  'academic_year',
  'reminders_enabled',
  // Contract 11 / WP17-A
  'current_semester',
  'is_admin',
  // Personal notifications ({name})
  'first_name',
];

const _statsAtKey = 'server_stats_at';

/// Keeps the parts of get_me() the app shows (cached for offline starts).
Future<Map<String, dynamic>> storeServerStats(
  SharedPreferences prefs,
  Map<String, dynamic> me,
) async {
  final stats = <String, dynamic>{for (final key in _statsKeys) key: me[key]};
  await prefs.setString(_statsKey, jsonEncode(stats));
  await prefs.setString(_statsAtKey, DateTime.now().toIso8601String());
  return stats;
}

/// Server stats (get_me: xp, current_streak, study_goal_minutes, semester).
/// Stale-while-revalidate: the copy saved on the phone at once (so the
/// semester and the Home header never wait for the network), then a fresh
/// get_me() in the background after start and after every sync.
class ServerStatsController
    extends Notifier<AsyncValue<Map<String, dynamic>?>> {
  @override
  AsyncValue<Map<String, dynamic>?> build() {
    if (!ref.watch(isSignedInProvider)) {
      return const AsyncData(null);
    }
    ref.watch(syncControllerProvider.select((s) => s.lastSyncedAt));
    ref.watch(serverStatsStoredProvider);
    final prefs = ref.read(sharedPrefsProvider);
    final api = ref.watch(kampusApiProvider);
    // B04: app_open already brought fresh stats a moment ago: no get_me.
    final at = DateTime.tryParse(prefs.getString(_statsAtKey) ?? '');
    final fresh =
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 1);
    if (api != null && !fresh) {
      unawaited(_refresh(api, prefs));
    }
    return AsyncData(_cachedStats(prefs));
  }

  Future<void> _refresh(KampusApi api, SharedPreferences prefs) async {
    try {
      final me = await api.getMe();
      if (me == null) {
        return;
      }
      final stats = await storeServerStats(prefs, me);
      if (ref.mounted) {
        state = AsyncData(stats);
      }
    } catch (error) {
      appLog.info('stats offline: $error');
    }
  }
}

Map<String, dynamic>? _cachedStats(SharedPreferences prefs) {
  final raw = prefs.getString(_statsKey);
  if (raw == null) {
    return null;
  }
  try {
    final v = jsonDecode(raw);
    return v is Map ? v.cast<String, dynamic>() : null;
  } on FormatException {
    return null;
  }
}

/// Bumped by the sync when it saved new stats on the phone (app_open,
/// account switch): the stats provider shows them at once. The sync must
/// never read / invalidate serverStatsProvider itself: that provider
/// watches the sync, so it is a provider loop (CircularDependencyError in
/// debug, every syncNow crashed, phone session 8 Dec). This tiny provider
/// depends on nothing, so the sync may touch it.
class ServerStatsStored extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final serverStatsStoredProvider = NotifierProvider<ServerStatsStored, int>(
  ServerStatsStored.new,
);

final serverStatsProvider =
    NotifierProvider<ServerStatsController, AsyncValue<Map<String, dynamic>?>>(
      ServerStatsController.new,
    );

final savedCardsProvider = StreamProvider<List<FeedCard>>((ref) {
  if (!ref.watch(isSignedInProvider)) return Stream.value(const []);
  return ref.watch(feedRepositoryProvider).watchSaved();
});

final lessonsDoneProvider = StreamProvider<int>((ref) {
  if (!ref.watch(isSignedInProvider)) return Stream.value(0);
  return ref.watch(feedRepositoryProvider).watchLessonsDone();
});
