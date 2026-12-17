import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/box_migration.dart';
import 'package:kampuslink/brain/fsrs.dart';

import 'vectors.dart';

void main() {
  final v = loadVector('boxes.json');

  test('boxes -> FSRS keeps the due day', () {
    for (final c in v['migration'] as List) {
      final i = c['in'] as Map<String, dynamic>;
      final out = migrateBox(
        cardId: i['id'] as int,
        box: i['box'] as int,
        dueDay: i['due'] as int?,
        lastDay: i['last'] as int?,
        today: i['today'] as int,
        reps: i['reps'] as int?,
        lapses: i['lapses'] as int?,
      );
      expect(out, FsrsCard.fromJson(c['out'] as Map<String, dynamic>), reason: '$i');
    }
  });

  test('box written back from the FSRS interval', () {
    for (final c in v['box_from_interval'] as List) {
      expect(boxFromInterval(c['interval'] as int), c['box']);
    }
  });

  test('only the missed skill cards come back sooner', () {
    final p = v['pull_skill'] as Map<String, dynamic>;
    final before = (p['before'] as List).map((j) => FsrsCard.fromJson(j as Map<String, dynamic>)).toList();
    final skill = {
      for (final e in (p['card_skill'] as Map<String, dynamic>).entries) int.parse(e.key): e.value as String,
    };
    final r = pullSkillCards(before, skill, p['missed_skill'] as String, p['today'] as int);
    expect(r.changed, (p['changed'] as List).cast<int>());
    expect(r.cards, (p['after'] as List).map((j) => FsrsCard.fromJson(j as Map<String, dynamic>)).toList());
  });

  test('brain day is the local calendar day since 2024-01-01', () {
    expect(brainDayOf(DateTime(2024, 1, 1, 23, 59)), 0);
    expect(brainDayOf(DateTime(2026, 12, 17, 0, 1)), 1081);
  });
}
