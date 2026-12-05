import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/push/push_registration.dart' show pushTarget;
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/ui/fhemt/streak.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Outbox implements OutboxRepository {
  final ops = <(String, Map<String, Object?>)>[];
  @override
  Future<String> enqueue(String kind, Map<String, Object?> payload, {String? replaceKey}) async {
    ops.add((kind, payload));
    return 'op';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _MapCache implements CoreLoopCache {
  final files = <String, String>{};
  @override
  String? read(String path) => files[path];
  @override
  Future<void> write(String path, String json) async => files[path] = json;
}

Map<String, Object?> _doc() => {
  'questions': [
    for (var i = 0; i < 5; i++)
      {
        'id': 'q:$i',
        'subject': 'svt',
        'correct': 0,
        'ar': {'prompt': 'س $i', 'options': ['أ', 'ب'], 'solution': 'ح'},
      },
  ],
};

void main() {
  test('get_streak -> StreakInfo (week, today, freezes, milestones)', () {
    final i = StreakInfo.fromJson({
      'rule': 'qualify',
      'current': 6,
      'today': {'answers': 3, 'need_answers': 5, 'done': false, 'daily5': true},
      'freezes': 2,
      'next_milestone': 7,
      'surprise_week': true,
      'daily5_week': 3,
      'to_celebrate': [3],
      'week': [
        for (final s in ['done', 'freeze', 'pause', 'today', 'missed', 'future', 'future'])
          {'day': '2026-12-01', 'state': s},
      ],
    });
    expect(i.current, 6);
    expect(i.todayProgress, closeTo(0.6, 1e-9));
    expect(i.daily5Today, isTrue);
    expect(i.freezes, 2);
    expect(i.toCelebrate, [3]);
    expect(i.week, [
      StreakDay.done,
      StreakDay.freeze,
      StreakDay.pause,
      StreakDay.today,
      StreakDay.missed,
      StreakDay.empty,
      StreakDay.empty,
    ]);
    expect(StreakInfo.fromJson(const {}).current, 0);
  });

  test('Daily 5: today\'s file, week ahead kept, done op clamped', () async {
    final asked = <String>[];
    final cache = _MapCache();
    final outbox = _Outbox();
    final repo = CoreLoopRepository(
      outbox: outbox,
      cache: cache,
      now: () => DateTime.utc(2026, 12, 14, 23, 30), // 15 Dec in Algiers
      fetch: (url) async {
        asked.add(url.path);
        if (url.path.contains('2026-12-17')) throw Exception('not published');
        return Uint8List.fromList(utf8.encode(jsonEncode(_doc())));
      },
    );
    expect(await repo.loadDaily5('m', 'ar'), hasLength(5));
    expect(asked.last, '/v1/daily5/m/2026-12-15.json');

    asked.clear();
    await repo.prefetchDaily5Ahead('m');
    expect(asked, hasLength(6)); // today already kept
    expect(cache.files.keys, isNot(contains('v1/daily5/m/2026-12-17.json')));

    await repo.recordDaily5Done(stream: 'm', score: 7, seconds: -3);
    expect(outbox.ops.single.$1, 'daily5_done');
    expect(outbox.ops.single.$2['score'], 5);
    expect(outbox.ops.single.$2['seconds'], 0);
  });

  test('Daily 5 progress: saved per answer, resumes, new day starts clean', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime.utc(2026, 12, 15, 10);
    ProviderContainer make() => ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        coreLoopRepositoryProvider.overrideWithValue(
          CoreLoopRepository(
            outbox: _Outbox(),
            now: () => now,
            fetch: (_) async => throw Exception(),
          ),
        ),
      ],
    );
    var c = make();
    await c.read(daily5ProgressProvider.notifier).answer(0, 2);
    await c.read(daily5ProgressProvider.notifier).answer(1, -1);
    await c.read(daily5ProgressProvider.notifier).answer(5, 0); // wrong index: ignored
    c.dispose();

    c = make(); // app closed and opened again
    expect(c.read(daily5ProgressProvider).answers, [2, -1]);
    await c.read(daily5ProgressProvider.notifier).finish(3);
    expect(c.read(daily5ProgressProvider).done, isTrue);
    c.dispose();

    now = DateTime.utc(2026, 12, 15, 23, 30); // 16 Dec in Algiers
    c = make();
    expect(c.read(daily5ProgressProvider).done, isFalse);
    expect(c.read(daily5ProgressProvider).answers, isEmpty);
    c.dispose();
  });

  test('push taps: Daily 5 / streak -> «تحدي اليوم», comeback -> its question', () {
    expect(pushTarget({'kind': 'daily5'}), '/daily5');
    expect(pushTarget({'kind': 'streak_save'}), '/daily5');
    expect(pushTarget({'kind': 'comeback', 'question_id': '9'}), '/question/9');
    expect(pushTarget({'kind': 'comeback'}), isNull);
    expect(pushTarget({'kind': 'channel', 'channel': 'se-physics'}), '/channels/se-physics');
    expect(pushTarget({'kind': 'channel', 'channel': '../x'}), isNull);
    expect(pushTarget({}), isNull);
  });
}
