import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/data/reports/content_reports.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

World _world(String ref, int number) => World(
  chapterRef: ref,
  number: number,
  title: '',
  poolSize: 30,
  levels: [
    for (var n = 1; n <= 10; n++)
      LevelSpec(number: n, planned: worldPlan[n - 1], mode: worldPlan[n - 1], pool: const []),
  ],
);

MapWorld _map(Map<int, LevelRecord> records, {bool unlocked = true}) =>
    MapWorld(world: _world('chapter_01', 1), unlocked: unlocked, records: records);

void main() {
  group('replay (founder 5 Dec)', () {
    test('every level up to the frontier is open, old ones included', () {
      final w = _map({for (var n = 1; n <= 9; n++) n: const LevelRecord(stars: 2, plays: 1)});
      for (var n = 1; n <= 10; n++) {
        expect(w.levelOpen(n), isTrue, reason: 'level $n');
      }
    });

    test('a star from a lesson game on level 5 opens 1-6 (2-4 had none)', () {
      final w = _map({5: const LevelRecord(stars: 1, plays: 1)});
      for (var n = 1; n <= 6; n++) {
        expect(w.levelOpen(n), isTrue, reason: 'level $n');
      }
      expect(w.levelOpen(7), isFalse);
      // the Play button stays at the frontier, not on the old level 2
      expect(currentLevel([w]), (world: 0, level: 6));
    });

    test('a played level stays open; a locked world opens nothing', () {
      expect(_map({3: const LevelRecord(plays: 1)}).levelOpen(3), isTrue);
      expect(_map({}).levelOpen(2), isFalse);
      expect(_map({1: const LevelRecord(stars: 3)}, unlocked: false).levelOpen(1), isFalse);
    });

    test('a finished world sends the Play button to the next open world', () {
      final done = _map({for (var n = 1; n <= 10; n++) n: const LevelRecord(stars: 3)});
      final next = MapWorld(world: _world('chapter_02', 2), unlocked: true, records: const {});
      expect(currentLevel([done, next]), (world: 1, level: 1));
      // every level of the finished world is still open for practice
      expect([for (var n = 1; n <= 10; n++) done.levelOpen(n)].every((x) => x), isTrue);
    });

    test('a weak replay never lowers stars or the best score', () {
      const old = LevelRecord(stars: 3, best: 95, firstDay: '2026-12-01', plays: 4);
      final out = applyGame(old, earned: 0, sharePct: 10, today: '2026-12-05');
      expect(out.record.stars, 3);
      expect(out.record.best, 95);
      expect(out.record.plays, 5);
      expect(out.gained, 0);
      expect(out.thirdStarWaits, isFalse);
    });

    test('anti-cramming: same day 3rd star waits, but the game is saved', () {
      const old = LevelRecord(stars: 2, best: 75, firstDay: '2026-12-05', plays: 1);
      final out = applyGame(old, earned: 3, sharePct: 100, today: '2026-12-05');
      expect(out.record.stars, 2);
      expect(out.thirdStarWaits, isTrue);
      expect(out.record.best, 100);
      expect(out.record.plays, 2);
      final later = applyGame(out.record, earned: 3, sharePct: 90, today: '2026-12-06');
      expect(later.record.stars, 3);
      expect(later.record.best, 100);
    });

    test('saveGame: replaying an old level keeps the record and its world', () async {
      SharedPreferences.setMockInitialValues({});
      final p = GameProgress(await SharedPreferences.getInstance(), now: () => DateTime(2026, 12, 5));
      const last = LastPlayed(
        moduleId: 3008,
        chapterRef: 'chapter_01',
        level: 2,
        worldNumber: 1,
        worldTitle: '',
        subject: 'arabic',
      );
      Future<LevelRecord> play(int level, int right) async => (await p.saveGame(
        moduleId: 3008,
        chapterRef: 'chapter_01',
        level: level,
        right: right,
        total: 10,
        seenIds: const [],
        last: last,
      )).record;
      await play(1, 8);
      await play(2, 8);
      await play(3, 6);
      expect((await play(2, 1)).stars, 2);
      final map = _map(p.world(3008, 'chapter_01'));
      expect(map.levelOpen(2), isTrue);
      expect(map.levelOpen(4), isTrue);
      expect(map.records[2]!.best, 80);
    });
  });

  group('report a mistake: targets of played items', () {
    test('pool ids', () {
      expect(reportTargetOf(poolId: 'q:5302'), (type: 'question', id: '5302', note: null));
      expect(reportTargetOf(poolId: 'c:3733'), (type: 'card', id: '3733', note: null));
      expect(reportTargetOf(poolId: 's:689:s2'), (type: 'set', id: '689', note: 'slide s2'));
    });

    test('a lesson question id when there is no pool id', () {
      expect(reportTargetOf(questionId: 12), (type: 'question', id: '12', note: null));
      expect(reportTargetOf(poolId: 'weird', questionId: 12), (type: 'question', id: '12', note: null));
    });

    test('nothing reportable', () {
      expect(reportTargetOf(), isNull);
      expect(reportTargetOf(poolId: 'x:1'), isNull);
    });
  });

  test('Arabic / French modules have their own subject', () {
    expect(subjectForModule(3008), FSubject.arabic);
    expect(subjectForModule(3009), FSubject.french);
  });
}
