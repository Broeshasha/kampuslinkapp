// Brain V1: the 4 kind levels and "ready to learn". Spec: docs/claude/BRAIN_V1_SPEC.md section 2.
import 'elo.dart';

/// Order matters: index = rank.
enum SkillLevel { newSkill, learning, gettingThere, solid }

extension SkillLevelName on SkillLevel {
  /// The name used in vectors, logs and the inspector.
  String get key => switch (this) {
        SkillLevel.newSkill => 'new',
        SkillLevel.learning => 'learning',
        SkillLevel.gettingThere => 'getting_there',
        SkillLevel.solid => 'solid',
      };
}

/// new: n < 2. solid: n >= 8 and theta >= 1.0. getting there: n >= 4 and theta >= 0.3. Else learning.
SkillLevel skillLevel(double theta, double n) {
  if (n < 2) return SkillLevel.newSkill;
  if (n >= 8 && theta >= 1.0) return SkillLevel.solid;
  if (n >= 4 && theta >= 0.3) return SkillLevel.gettingThere;
  return SkillLevel.learning;
}

SkillLevel levelOf(SkillRating? r) => r == null ? SkillLevel.newSkill : skillLevel(r.theta, r.n);

/// Ready to learn = every prerequisite at least "getting there". A skill without a rating is "new".
/// [knownSkills]: when given, prerequisites not in it are ignored (bad data must not block a skill).
bool isReady(Iterable<String> prereqs, Map<String, SkillRating> states, {Set<String>? knownSkills}) {
  for (final p in prereqs) {
    if (knownSkills != null && !knownSkills.contains(p)) continue;
    if (levelOf(states[p]).index < SkillLevel.gettingThere.index) return false;
  }
  return true;
}
