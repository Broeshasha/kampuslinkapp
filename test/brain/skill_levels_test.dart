import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/elo.dart';
import 'package:kampuslink/brain/skill_levels.dart';

import 'vectors.dart';

void main() {
  final v = loadVector('levels.json');

  test('levels match the vectors', () {
    for (final c in v['levels'] as List) {
      expect(skillLevel(dbl(c['theta']), dbl(c['n'])).key, c['level'], reason: '$c');
    }
  });

  test('ready to learn matches the vectors', () {
    final r = v['readiness'] as Map<String, dynamic>;
    final states = {
      for (final e in (r['states'] as Map<String, dynamic>).entries)
        e.key: SkillRating(theta: dbl((e.value as List)[0]), n: dbl((e.value as List)[1])),
    };
    for (final c in r['cases'] as List) {
      final known = c['known'] == null ? null : (c['known'] as List).cast<String>().toSet();
      expect(isReady((c['prereqs'] as List).cast<String>(), states, knownSkills: known), c['ready'], reason: '$c');
    }
  });
}
