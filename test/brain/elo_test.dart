import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/elo.dart';
import 'package:kampuslink/brain/skill_levels.dart';

import 'vectors.dart';

void main() {
  final v = loadVector('elo.json');

  test('single Elo updates match the vectors', () {
    final cases = v['single'] as List;
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final i = c['in'] as Map<String, dynamic>, o = c['out'] as Map<String, dynamic>;
      final b = bFromDifficulty(i['difficulty'] as int?);
      final score = answerScore(correct: i['correct'] as bool, hintUsed: i['hint'] as bool);
      final w = sourceWeight(i['source'] as String);
      final u = eloUpdate(theta: dbl(i['theta']), n: dbl(i['n']), b: b, score: score, weight: w);
      expect(b, dbl(o['b']));
      expect(score, dbl(o['score']));
      expect(w, dbl(o['weight']));
      expect(pSuccess(dbl(i['theta']), b), closeTo(dbl(o['p']), tol));
      expect(kFactor(dbl(i['n'])), closeTo(dbl(o['k']), tol));
      expect(u.theta, closeTo(dbl(o['theta']), tol), reason: '$i');
      expect(u.n, closeTo(dbl(o['n']), tol));
    }
  });

  test('answer sequences match the vectors', () {
    for (final seq in v['sequences'] as List) {
      var r = const SkillRating();
      for (final s in seq['steps'] as List) {
        r = applyAnswer(r,
            difficulty: s['difficulty'] as int?,
            correct: s['correct'] as bool,
            hintUsed: s['hint'] as bool,
            source: s['source'] as String,
            day: 700);
        expect(r.theta, closeTo(dbl(s['theta']), tol), reason: seq['name'] as String);
        expect(r.n, closeTo(dbl(s['n']), tol));
        expect(levelOf(r).key, s['level']);
      }
    }
  });
}
