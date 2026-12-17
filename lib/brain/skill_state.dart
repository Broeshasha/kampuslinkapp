// Brain V1: skill state jsonb v1 (brain_skill_state.state).
// Spec: docs/claude/BRAIN_V1_SPEC.md section 6. {"v":1, "s":{skill_id:[theta, n, last_day]}, ...other keys kept}
import 'dart:convert';

import 'elo.dart';
import 'fsrs.dart' show roundHalfUp;

const int skillStateVersion = 1;
const int maxSkillStateBytes = 60000;

/// theta is stored with 4 decimals (floor(x * 10000 + 0.5) / 10000).
Map<String, Object?> encodeSkillState(Map<String, SkillRating> skills, {Map<String, Object?> extra = const {}}) {
  final keys = skills.keys.toList()..sort();
  final obj = <String, Object?>{
    ...extra,
    'v': skillStateVersion,
    's': {
      for (final k in keys)
        k: [roundHalfUp(skills[k]!.theta * 10000.0) / 10000.0, skills[k]!.n, skills[k]!.lastDay],
    },
  };
  if (utf8.encode(jsonEncode(obj)).length > maxSkillStateBytes) {
    throw StateError('skill state over the size cap');
  }
  return obj;
}

/// Throws FormatException on another version (the phone then keeps its own state).
({Map<String, SkillRating> skills, Map<String, Object?> extra}) decodeSkillState(Map<String, dynamic> obj) {
  if (obj['v'] != skillStateVersion) throw const FormatException('unknown skill state version');
  final s = (obj['s'] as Map?) ?? const {};
  final skills = <String, SkillRating>{
    for (final e in s.entries)
      e.key as String: SkillRating(
        theta: ((e.value as List)[0] as num).toDouble(),
        n: ((e.value as List)[1] as num).toDouble(),
        lastDay: ((e.value as List)[2] as num).toInt(),
      ),
  };
  final extra = <String, Object?>{
    for (final e in obj.entries)
      if (e.key != 'v' && e.key != 's') e.key: e.value,
  };
  return (skills: skills, extra: extra);
}
