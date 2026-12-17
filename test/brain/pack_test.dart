import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/card_memory_pack.dart';
import 'package:kampuslink/brain/elo.dart';
import 'package:kampuslink/brain/fsrs.dart';
import 'package:kampuslink/brain/skill_state.dart';

import 'vectors.dart';

void main() {
  test('packed card memory: Dart gives the same base64 as Python', () {
    final v = loadVector('card_pack.json');
    final cards = (v['cards'] as List).map((j) => FsrsCard.fromJson(j as Map<String, dynamic>)).toList();
    final text = packCards(cards);
    expect(text, v['base64']);
    final decoded = unpackCards(text);
    expect(decoded, (v['decoded'] as List).map((j) => FsrsCard.fromJson(j as Map<String, dynamic>)).toList());
    expect(packCards(decoded), text);
    expect(packCards(const []), v['empty_base64']);
    expect(unpackCards(v['empty_base64'] as String), isEmpty);
    expect(base64.decode(text).length / cards.length, lessThanOrEqualTo(16));
    expect(() => unpackCards('Ag=='), throwsFormatException);
  });

  test('skill state v1 matches the vectors', () {
    final v = loadVector('skill_state.json');
    final inp = v['in'] as Map<String, dynamic>;
    final skills = {
      for (final e in (inp['skills'] as Map<String, dynamic>).entries)
        e.key: SkillRating(
          theta: dbl((e.value as List)[0]),
          n: dbl((e.value as List)[1]),
          lastDay: (e.value as List)[2] as int,
        ),
    };
    final enc = encodeSkillState(skills, extra: (inp['extra'] as Map<String, dynamic>));
    // compare as parsed JSON (number formatting may differ, values may not)
    expect(jsonDecode(jsonEncode(enc)), v['encoded']);
    final dec = decodeSkillState(v['encoded'] as Map<String, dynamic>);
    expect(dec.extra, inp['extra']);
    for (final e in dec.skills.entries) {
      final want = (v['encoded']['s'] as Map)[e.key] as List;
      expect([e.value.theta, e.value.n, e.value.lastDay], [dbl(want[0]), dbl(want[1]), want[2]]);
    }
    expect(() => decodeSkillState({'v': 2, 's': {}}), throwsFormatException);
  });
}
