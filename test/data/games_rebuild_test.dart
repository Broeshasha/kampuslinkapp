// Games audit 9 Dec (A-E): the worlds are built again when the lessons
// finish downloading and when game files come late; one failed chapter
// file keeps the others; chapter files 2-4 at a time; the reason a subject
// has no worlds.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _module = 3002;
const _manifest = 'v1/m/3002/5-0123456789abcdef/manifest.json';

/// Two chapters, one lesson each, 12 quiz questions per lesson.
Map<String, dynamic> _bundle() => {
  'module': {'id': _module, 'name': 'Physics'},
  'version': 5,
  'languages': ['ar', 'en'],
  'lessons': [
    for (final c in [1, 2])
      {
        'id': 500 + c,
        'position': c,
        'unit': {
          'number': c,
          'ref': 'chapter_0$c',
          'title': {'ar': 'فصل $c', 'en': 'Chapter $c'},
        },
        'i18n': {
          'ar': {'title': 'درس $c', 'blocks': <Object?>[]},
          'en': {'title': 'Lesson $c', 'blocks': <Object?>[]},
        },
        'cards': <Object?>[],
        'questions': [
          for (var q = 0; q < 12; q++)
            {
              'id': 6000 + c * 100 + q,
              'kind': 'mcq',
              'correct_index': 1,
              'position': q,
              'i18n': {
                'en': {'prompt': 'Q $c.$q?', 'options': ['x$q', 'right$q', 'z$q'], 'explanation': 'b'},
                'ar': {'prompt': 'س $c.$q؟', 'options': ['أ$q', 'صحيح$q', 'ج$q'], 'explanation': 'ل'},
              },
            },
        ],
      },
  ],
  'sets': <Object?>[],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

List<Map<String, Object?>> _entries(int c) => [
  for (var q = 0; q < 12; q++)
    {
      'id': 'q:${6000 + c * 100 + q}',
      'src': 'quiz',
      'kind': 'recall',
      'level': 1 + q % 3,
      'lesson_id': 500 + c,
      'question_id': 6000 + c * 100 + q,
      'chapter_ref': 'chapter_0$c',
      'duel_ok': true,
    },
];

/// A CDN with [chapters] chapter files. [blob] may throw / wait per chapter.
class _Cdn {
  _Cdn({this.chapters = 2, this.noDuels = false});

  final int chapters;
  final bool noDuels;
  final calls = <String>[];
  var active = 0, maxActive = 0;

  /// Chapter numbers whose file fails now.
  final failing = <int>{};

  /// When set, chapter files wait for it.
  Completer<void>? gate;
  Duration delay = Duration.zero;

  late final _blobs = {
    for (var c = 1; c <= chapters; c++) c: utf8.encode(jsonEncode({'file': c, 'entries': _entries(c <= 2 ? c : 1)})),
  };
  String _sha(int c) => sha256.convert(_blobs[c]!).toString();

  Future<Uint8List> get(Uri url) async {
    calls.add(url.path);
    if (url.path.endsWith('manifest.json')) {
      return Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'duels': [
              if (!noDuels)
                for (var c = 1; c <= chapters; c++)
                  {'chapter_ref': 'chapter_0$c', 'path': 'v1/b/${_sha(c)}.json', 'sha256': _sha(c)},
            ],
          }),
        ),
      );
    }
    final c = _blobs.keys.firstWhere((k) => url.path.contains(_sha(k)));
    active++;
    if (active > maxActive) maxActive = active;
    try {
      if (gate != null) await gate!.future;
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (failing.contains(c)) throw StateError('HTTP 503');
      return Uint8List.fromList(_blobs[c]!);
    } finally {
      active--;
    }
  }

  int get chapterCalls => calls.where((p) => !p.endsWith('manifest.json')).length;
}

class _FakeSync extends SyncController {
  @override
  SyncState build() => const SyncState();
  void set(SyncState s) => state = s;
}

void main() {
  late AppDatabase db;
  var now = DateTime(2026, 12, 9, 10);
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime(2026, 12, 9, 10);
  });
  tearDown(() => db.close());

  DuelPoolStore store(_Cdn cdn, {String? path = _manifest, int concurrency = 3}) => DuelPoolStore(
    db: db,
    get: cdn.get,
    manifestPath: (_) => path,
    concurrency: concurrency,
    now: () => now,
  );

  group('DuelPoolStore', () {
    test('one failed chapter file keeps the others; it is tried again later', () async {
      final cdn = _Cdn(chapters: 3)..failing.add(2);
      final s = store(cdn);
      expect(await s.refresh(_module), isTrue);
      var pools = await s.cached(_module);
      expect(pools.chapters.keys, ['chapter_01', 'chapter_03']);
      expect(pools.missing, ['chapter_02']);
      expect(s.status(_module), PoolStatus.partial);
      // not again at once (no hammering)
      expect(await s.refresh(_module), isFalse);
      expect(cdn.chapterCalls, 3);
      // later: only the failed file is downloaded
      cdn.failing.clear();
      now = now.add(const Duration(minutes: 2));
      expect(await s.refresh(_module), isTrue);
      expect(cdn.chapterCalls, 4);
      pools = await s.cached(_module);
      expect(pools.chapters.keys, ['chapter_01', 'chapter_02', 'chapter_03']);
      expect(pools.missing, isEmpty);
      expect(s.status(_module), PoolStatus.ready);
    });

    test('chapter files come 3 at a time (never all at once, never one by one)', () async {
      final cdn = _Cdn(chapters: 9)..delay = const Duration(milliseconds: 20);
      expect(await store(cdn).refresh(_module), isTrue);
      expect(cdn.maxActive, 3);
      expect((await store(cdn).cached(_module)).chapters.length, 9);
      final two = _Cdn(chapters: 9)..delay = const Duration(milliseconds: 20);
      expect(await store(two, concurrency: 2).refresh(3003), isTrue);
      expect(two.maxActive, 2);
    });

    test('two opens share one download', () async {
      final cdn = _Cdn()..gate = Completer<void>();
      final s = store(cdn);
      final a = s.refresh(_module);
      final b = s.refresh(_module);
      expect(s.status(_module), PoolStatus.downloading);
      cdn.gate!.complete();
      expect(await a, isTrue);
      expect(await b, isTrue);
      expect(cdn.calls.where((p) => p.endsWith('manifest.json')).length, 1);
    });

    test('why there are no pools: no path, no game questions, failed', () async {
      expect(store(_Cdn(), path: null).status(_module), PoolStatus.noPath);

      final none = store(_Cdn(noDuels: true));
      expect(await none.refresh(_module), isFalse);
      expect(none.status(_module), PoolStatus.noGames);
      expect(none.mayRefresh(_module), isFalse); // same manifest: not again

      final cdn = _Cdn()..failing.addAll({1, 2});
      final bad = store(cdn);
      expect(await bad.refresh(_module), isFalse);
      expect(bad.status(_module), PoolStatus.failed);
      expect(bad.mayRefresh(_module), isFalse);
      bad.forgetFailure(_module); // «Retry»
      expect(bad.mayRefresh(_module), isTrue);
    });
  });

  group('gamesEmptyReason', () {
    GamesEmpty why({
      LessonsPhase lessons = LessonsPhase.complete,
      bool hasLessons = true,
      PoolStatus pools = PoolStatus.ready,
      bool stored = false,
      bool online = true,
    }) => gamesEmptyReason(
      lessons: lessons,
      hasLessons: hasLessons,
      pools: pools,
      poolsStored: stored,
      online: online,
    );

    test('coming soon only when there are no game questions (or not published)', () {
      expect(why(lessons: LessonsPhase.downloading, hasLessons: false), GamesEmpty.lessonsDownloading);
      expect(why(lessons: LessonsPhase.downloading, stored: true), GamesEmpty.lessonsDownloading);
      expect(why(hasLessons: false, pools: PoolStatus.noPath), GamesEmpty.notPublished);
      expect(why(hasLessons: false), GamesEmpty.noLessons);
      expect(why(pools: PoolStatus.downloading), GamesEmpty.poolsDownloading);
      expect(why(pools: PoolStatus.failed), GamesEmpty.poolsFailed);
      expect(why(pools: PoolStatus.failed, online: false), GamesEmpty.offline);
      expect(why(pools: PoolStatus.noGames), GamesEmpty.noGameQuestions);
      expect(why(stored: true, lessons: LessonsPhase.incomplete), GamesEmpty.noLessons);
      expect(why(stored: true, pools: PoolStatus.partial), GamesEmpty.poolsFailed);
      expect(why(stored: true), GamesEmpty.noGameQuestions);
    });

    test('lessons phase: downloading now, or waiting its turn in a running pass', () {
      expect(lessonsPhase(busy: true, running: false, incomplete: false), LessonsPhase.downloading);
      expect(lessonsPhase(busy: false, running: true, incomplete: true), LessonsPhase.downloading);
      expect(lessonsPhase(busy: false, running: true, incomplete: false), LessonsPhase.complete);
      expect(lessonsPhase(busy: false, running: false, incomplete: true), LessonsPhase.incomplete);
    });
  });

  group('gameModuleProvider', () {
    Future<(ProviderContainer, _FakeSync)> container(DuelPoolStore s, {Duration wait = firstPoolWait}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          duelPoolStoreProvider.overrideWithValue(s),
          connectivityProvider.overrideWith((ref) => Stream.value(true)),
          syncControllerProvider.overrideWith(_FakeSync.new),
          firstPoolWaitProvider.overrideWithValue(wait),
        ],
      );
      addTearDown(c.dispose);
      return (c, c.read(syncControllerProvider.notifier) as _FakeSync);
    }

    Future<GameModule> next(ProviderContainer c, bool Function(GameModule m) until) async {
      final key = gameModuleProvider((_module, 'en'));
      for (var i = 0; i < 200; i++) {
        final v = c.read(key);
        if (!v.isLoading && v.value != null && until(v.value!)) return v.value!;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('no such value: ${c.read(key)}');
    }

    test('rebuilt when the lessons finish downloading (no restart, no Retry)', () async {
      final (c, sync) = await container(store(_Cdn()));
      final sub = c.listen(gameModuleProvider((_module, 'en')), (_, _) {});
      addTearDown(sub.close);
      sync.set(const SyncState(downloading: {_module}, progress: {_module: (done: 0, total: 2)}));
      final first = await next(c, (_) => true);
      expect(first.isEmpty, isTrue);
      expect(first.emptyReason, GamesEmpty.lessonsDownloading);
      // the download ends: lessons stored, module complete
      await BundleImporter(db).importBundle(_bundle());
      sync.set(const SyncState());
      final after = await next(c, (m) => !m.isEmpty);
      expect(after.worlds.length, 2);
      expect(after.emptyReason, GamesEmpty.none);
    });

    test('game files that come after the first wait update the worlds', () async {
      await BundleImporter(db).importBundle(_bundle());
      final cdn = _Cdn()..gate = Completer<void>();
      final (c, _) = await container(store(cdn), wait: const Duration(milliseconds: 30));
      final sub = c.listen(gameModuleProvider((_module, 'en')), (_, _) {});
      addTearDown(sub.close);
      final first = await next(c, (_) => true);
      expect(first.emptyReason, GamesEmpty.poolsDownloading);
      cdn.gate!.complete();
      final after = await next(c, (m) => !m.isEmpty);
      expect(after.worlds.length, 2);
    });

    test('failed game files: «failed» (not coming soon), Retry brings the worlds', () async {
      await BundleImporter(db).importBundle(_bundle());
      final cdn = _Cdn()..failing.addAll({1, 2});
      final s = store(cdn);
      final (c, _) = await container(s);
      final key = gameModuleProvider((_module, 'en'));
      final sub = c.listen(key, (_, _) {});
      addTearDown(sub.close);
      expect((await next(c, (_) => true)).emptyReason, GamesEmpty.poolsFailed);
      cdn.failing.clear();
      s.forgetFailure(_module);
      c.invalidate(key);
      expect((await next(c, (m) => !m.isEmpty)).worlds.length, 2);
    });

    test('one chapter file failed: the other world is there', () async {
      await BundleImporter(db).importBundle(_bundle());
      final (c, _) = await container(store(_Cdn()..failing.add(2)));
      final sub = c.listen(gameModuleProvider((_module, 'en')), (_, _) {});
      addTearDown(sub.close);
      final m = await next(c, (_) => true);
      expect(m.worlds.map((w) => w.chapterRef), ['chapter_01']);
    });
  });
}
