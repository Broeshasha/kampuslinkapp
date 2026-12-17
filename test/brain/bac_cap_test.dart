import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/bac_cap.dart';
import 'package:kampuslink/brain/box_migration.dart';
import 'package:kampuslink/brain/fsrs.dart';

import 'vectors.dart';

void main() {
  final v = loadVector('bac_cap.json');
  final bac = v['bac_day'] as int;
  final cap = v['cap_day'] as int;

  test('constants and hash match the Python reference', () {
    expect(bacCapDays, v['cap_days']);
    expect(bacSpreadDays, v['spread_days']);
    expect(bacSpreadMinDays, v['spread_min_days']);
    expect(bacLastDueDays, v['last_due_days']);
    expect(cap, bac - bacCapDays);
    for (final h in v['hash31'] as List) {
      expect(bacCapHash31(h['in'] as String), h['out']);
    }
  });

  test('cap cases match the vectors', () {
    for (final c in v['cases'] as List) {
      expect(bacCapDue(c['id'] as int, c['due'] as int, c['today'] as int, c['bac_day'] as int?), c['out'],
          reason: '$c');
    }
  });

  test('capped reviews match the vectors', () {
    final f = Fsrs();
    for (final seq in v['sequences'] as List) {
      FsrsCard? card;
      for (final st in seq['steps'] as List) {
        final r = f.review(card, Grade.byName(st['grade'] as String), st['day'] as int,
            cardId: seq['id'] as int, bacDay: bac);
        card = r.card;
        expect(card.s, closeTo(dbl(st['s']), tol), reason: '${seq['name']} s');
        expect(card.due, st['due'], reason: '${seq['name']} due');
        expect(card.reps, st['reps']);
        expect(card.lapses, st['lapses']);
        expect(r.interval, st['interval']);
        expect(boxFromInterval(r.interval), st['box']);
      }
    }
  });

  test('a bac date edit re-caps the cards', () {
    final a = v['apply'] as Map<String, dynamic>;
    final before = (a['before'] as List).map((c) => FsrsCard.fromJson(c as Map<String, dynamic>)).toList();
    final r = applyBacCap(before, a['today'] as int, bac);
    expect(r.changed, a['changed']);
    expect(r.cards.map((c) => c.toJson()).toList(),
        (a['after'] as List).map((c) => FsrsCard.fromJson(c as Map<String, dynamic>).toJson()).toList());
  });

  test('spread: never after the cap day, at least 3 weeks wide, no card pulled to the next days', () {
    for (var today = 1000; today < cap + 5; today++) {
      for (var id = 0; id < 30; id++) {
        final d = bacCapDue(id, cap + 50, today, bac);
        if (today >= cap - bacSpreadDays + 1) {
          // inside the window: normal interval, but never after bac - 3 (advisor 17 Dec, evening)
          expect(d, lessThanOrEqualTo(bac - bacLastDueDays));
          expect(d, greaterThanOrEqualTo(today + 1 > bac - bacCapDays + 1 ? today + 1 : bac - bacCapDays + 1));
        } else {
          expect(d, lessThanOrEqualTo(cap));
          expect(d, greaterThanOrEqualTo(cap - bacSpreadDays + 1));
          expect(d - today, greaterThan(14));
        }
      }
    }
    expect(bacCapDue(7, 5000, 1100, null), 5000);
  });

  test('never a due day after bac - 3 while today is before it; the last 3 days unchanged', () {
    for (var today = bac - 40; today < bac + 2; today++) {
      for (var due = today; due < bac + 60; due += 3) {
        for (final id in [0, 7, 101]) {
          final d = bacCapDue(id, due, today, bac);
          expect(d, lessThanOrEqualTo(due));
          if (today < bac - bacLastDueDays) {
            expect(d, lessThanOrEqualTo(bac - bacLastDueDays));
            expect(d, greaterThan(due == today ? today - 1 : today));
          } else {
            expect(d, due);
          }
        }
      }
    }
  });
}
