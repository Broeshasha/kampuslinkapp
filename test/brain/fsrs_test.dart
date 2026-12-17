import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/box_migration.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/brain/skill_levels.dart';

import 'vectors.dart';

void main() {
  final v = loadVector('fsrs.json');
  final f = Fsrs(
    w: (v['w'] as List).map(dbl).toList(),
    retention: dbl(v['retention']),
    maxInterval: v['max_interval'] as int,
  );

  test('FSRS-6 defaults', () {
    expect(fsrs6DefaultW, (v['w'] as List).map(dbl).toList());
    expect(f.factor, closeTo(dbl(v['factor']), 1e-12));
    expect(f.retrievability(10, 10), closeTo(0.9, 1e-12));
  });

  test('retrievability and intervals', () {
    for (final c in v['formulas'] as List) {
      expect(f.retrievability(c['t'] as int, dbl(c['s'])), closeTo(dbl(c['r']), tol));
      expect(f.intervalDays(dbl(c['s'])), c['interval']);
    }
  });

  test('review sequences match the vectors (incl. lapses and the py-fsrs reference)', () {
    for (final seq in v['sequences'] as List) {
      final name = seq['name'] as String;
      FsrsCard? card = seq['start'] == null ? null : FsrsCard.fromJson(seq['start'] as Map<String, dynamic>);
      for (final st in seq['steps'] as List) {
        final day = st['day'] as int;
        if (card != null && st['r_before'] != null) {
          expect(f.retrievability(day - card.last, card.s), closeTo(dbl(st['r_before']), tol), reason: name);
        }
        final r = f.review(card, Grade.byName(st['grade'] as String), day, cardId: 101);
        card = r.card;
        expect(card.s, closeTo(dbl(st['s']), tol), reason: '$name s');
        expect(card.d, closeTo(dbl(st['d']), tol), reason: '$name d');
        expect(card.due, st['due'], reason: name);
        expect(card.last, st['last']);
        expect(card.reps, st['reps']);
        expect(card.lapses, st['lapses'], reason: name);
        expect(r.interval, st['interval']);
        expect(boxFromInterval(r.interval), st['box']);
      }
      final ref = seq['reference'];
      if (ref != null) {
        expect(card!.s, closeTo(dbl(ref['s']), dbl(ref['tolerance'])));
        expect(card.d, closeTo(dbl(ref['d']), dbl(ref['tolerance'])));
      }
    }
  });

  test('answer -> grade matches the vectors', () {
    for (final c in v['grades'] as List) {
      final g = gradeFromAnswer(
        correct: c['correct'] as bool,
        hintUsed: c['hint'] as bool,
        timeMs: c['time_ms'] as int,
        expectedTimeS: c['expected_time_s'] as num?,
        level: c['level'] == 'solid' ? SkillLevel.solid : SkillLevel.learning,
      );
      expect(g.name, c['grade'], reason: '$c');
    }
  });
}
