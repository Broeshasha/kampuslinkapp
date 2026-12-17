// Brain V1 skill meter (Elo per skill). Spec: docs/claude/BRAIN_V1_SPEC.md section 1.
// Pure Dart: no Flutter, no providers. Reference: tools/brain/brain_core.py.
import 'dart:math' as math;

const double thetaMin = -4.0;
const double thetaMax = 4.0;

/// Sources whose answers count with half weight (time pressure, no hints).
const Set<String> fairSources = {'night_battle', 'challenge'};

/// Content difficulty 1/2/3 -> b = -1/0/+1. Missing or odd values count as 2 (b = 0).
double bFromDifficulty(int? difficulty) => switch (difficulty) {
      1 => -1.0,
      3 => 1.0,
      _ => 0.0,
    };

/// Chance of success P = 1 / (1 + e^-(theta - b)).
double pSuccess(double theta, double b) => 1.0 / (1.0 + math.exp(-(theta - b)));

/// K = max(0.1, 0.4 / (1 + 0.05 n)), n = weighted answer count before this answer.
double kFactor(double n) => math.max(0.1, 0.4 / (1.0 + 0.05 * n));

/// 1 right, 0.5 right with a hint, 0 wrong.
double answerScore({required bool correct, required bool hintUsed}) =>
    !correct ? 0.0 : (hintUsed ? 0.5 : 1.0);

double sourceWeight(String? source) => fairSources.contains(source) ? 0.5 : 1.0;

/// One skill's meter: rating theta, weighted count n, last brain day seen.
class SkillRating {
  const SkillRating({this.theta = 0.0, this.n = 0.0, this.lastDay = 0});
  final double theta;
  final double n;
  final int lastDay;

  @override
  String toString() => 'SkillRating($theta, $n, $lastDay)';
}

/// One answer: theta += w * K(n) * (score - P), clamped to [-4, 4]; n += w.
({double theta, double n}) eloUpdate({
  required double theta,
  required double n,
  required double b,
  required double score,
  double weight = 1.0,
}) {
  final p = pSuccess(theta, b);
  final t2 = (theta + weight * kFactor(n) * (score - p)).clamp(thetaMin, thetaMax).toDouble();
  return (theta: t2, n: n + weight);
}

/// Convenience: apply one answer to a [SkillRating].
SkillRating applyAnswer(
  SkillRating r, {
  required int? difficulty,
  required bool correct,
  required bool hintUsed,
  required String? source,
  required int day,
  double? b,
}) {
  final u = eloUpdate(
    theta: r.theta,
    n: r.n,
    b: b ?? bFromDifficulty(difficulty),
    score: answerScore(correct: correct, hintUsed: hintUsed),
    weight: sourceWeight(source),
  );
  return SkillRating(theta: u.theta, n: u.n, lastDay: day);
}
