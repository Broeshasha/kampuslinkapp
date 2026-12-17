// Brain V1 memory engine: FSRS-6 with its 21 default parameters, desired retention 0.9.
// Spec: docs/claude/BRAIN_V1_SPEC.md section 3. Reference: tools/brain/brain_core.py (py-fsrs 6 formulas).
// Days are brain days (whole local days since 2024-01-01). No learning steps: Again = due again today (the picker
// shows it in the NEXT session). With a bac day, Hard/Good/Easy due days go through bacCapDue (spec 3.2).
import 'dart:math' as math;

import 'bac_cap.dart';
import 'skill_levels.dart';

/// FSRS-6 default parameters w0..w20 (py-fsrs 6 DEFAULT_PARAMETERS).
const List<double> fsrs6DefaultW = [
  0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796, //
  1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
];

const double desiredRetention = 0.9;
const int fsrsMaxInterval = 36500;
const double stabilityMin = 0.001;

enum Grade {
  again(1),
  hard(2),
  good(3),
  easy(4);

  const Grade(this.value);
  final int value;

  static Grade byName(String name) => Grade.values.firstWhere((g) => g.name == name);
}

/// floor(x + 0.5), identical in Python and Dart.
int roundHalfUp(double x) => (x + 0.5).floor();

/// One reviewed card. Never-reviewed cards have no FsrsCard.
class FsrsCard {
  const FsrsCard({
    required this.id,
    required this.s,
    required this.d,
    required this.due,
    required this.last,
    required this.reps,
    required this.lapses,
  });

  final int id;
  final double s; // stability, days
  final double d; // difficulty 1..10
  final int due; // brain day
  final int last; // brain day of the last review
  final int reps;
  final int lapses;

  FsrsCard copyWith({int? due}) =>
      FsrsCard(id: id, s: s, d: d, due: due ?? this.due, last: last, reps: reps, lapses: lapses);

  Map<String, Object> toJson() =>
      {'id': id, 's': s, 'd': d, 'due': due, 'last': last, 'reps': reps, 'lapses': lapses};

  factory FsrsCard.fromJson(Map<String, dynamic> j) => FsrsCard(
        id: (j['id'] as num).toInt(),
        s: (j['s'] as num).toDouble(),
        d: (j['d'] as num).toDouble(),
        due: (j['due'] as num).toInt(),
        last: (j['last'] as num).toInt(),
        reps: (j['reps'] as num).toInt(),
        lapses: (j['lapses'] as num).toInt(),
      );

  @override
  bool operator ==(Object other) =>
      other is FsrsCard &&
      other.id == id &&
      other.s == s &&
      other.d == d &&
      other.due == due &&
      other.last == last &&
      other.reps == reps &&
      other.lapses == lapses;

  @override
  int get hashCode => Object.hash(id, s, d, due, last, reps, lapses);

  @override
  String toString() => 'FsrsCard(${toJson()})';
}

// ---- answer -> grade --------------------------------------------------------

const double defaultExpectedTimeS = 30.0;
const int timeCapMs = 600000;
const double slowFactor = 2.0;
const double fastFactor = 0.5;

/// wrong = Again; right with hint or very slow (> 2x expected) = Hard;
/// right and fast (<= 0.5x expected, time known) on a skill that is "solid" BEFORE this answer = Easy; else Good.
Grade gradeFromAnswer({
  required bool correct,
  required bool hintUsed,
  required int? timeMs,
  required num? expectedTimeS,
  required SkillLevel level,
}) {
  if (!correct) return Grade.again;
  final exp = (expectedTimeS != null && expectedTimeS > 0) ? expectedTimeS.toDouble() : defaultExpectedTimeS;
  final t = math.min(timeMs ?? 0, timeCapMs);
  if (hintUsed || t > slowFactor * exp * 1000.0) return Grade.hard;
  if (t > 0 && t <= fastFactor * exp * 1000.0 && level == SkillLevel.solid) return Grade.easy;
  return Grade.good;
}

// ---- the scheduler ------------------------------------------------------------

class Fsrs {
  Fsrs({List<double> w = fsrs6DefaultW, this.retention = desiredRetention, this.maxInterval = fsrsMaxInterval})
      : w = List<double>.unmodifiable(w) {
    if (w.length != 21) throw ArgumentError('FSRS-6 needs 21 parameters');
    decay = -this.w[20];
    factor = math.pow(0.9, 1.0 / decay).toDouble() - 1.0;
  }

  final List<double> w;
  final double retention;
  final int maxInterval;
  late final double decay;
  late final double factor;

  double retrievability(num t, double s) => math.pow(1.0 + factor * t / s, decay).toDouble();

  double initStability(Grade g) => math.max(w[g.value - 1], stabilityMin);

  double _initDifficultyRaw(Grade g) => w[4] - math.exp(w[5] * (g.value - 1)) + 1.0;

  double initDifficulty(Grade g) => _initDifficultyRaw(g).clamp(1.0, 10.0).toDouble();

  double nextDifficulty(double d, Grade g) {
    final delta = -w[6] * (g.value - 3);
    final d2 = d + (10.0 - d) * delta / 9.0;
    final d3 = w[7] * _initDifficultyRaw(Grade.easy) + (1.0 - w[7]) * d2;
    return d3.clamp(1.0, 10.0).toDouble();
  }

  double recallStability(double d, double s, double r, Grade g) {
    final hard = g == Grade.hard ? w[15] : 1.0;
    final easy = g == Grade.easy ? w[16] : 1.0;
    return s *
        (1.0 +
            math.exp(w[8]) *
                (11.0 - d) *
                math.pow(s, -w[9]) *
                (math.exp((1.0 - r) * w[10]) - 1.0) *
                hard *
                easy);
  }

  double forgetStability(double d, double s, double r) {
    final longTerm = w[11] *
        math.pow(d, -w[12]) *
        (math.pow(s + 1.0, w[13]) - 1.0) *
        math.exp((1.0 - r) * w[14]);
    final shortTerm = s / math.exp(w[17] * w[18]);
    return math.min(longTerm.toDouble(), shortTerm);
  }

  double shortTermStability(double s, Grade g) {
    var inc = math.exp(w[17] * (g.value - 3 + w[18])) * math.pow(s, -w[19]);
    if (g.value >= Grade.hard.value) inc = math.max(inc, 1.0);
    return s * inc;
  }

  int intervalDays(double s) {
    final raw = s / factor * (math.pow(retention, 1.0 / decay) - 1.0);
    return roundHalfUp(raw).clamp(1, maxInterval);
  }

  /// One review on brain day [today]. [card] null = first review of card [cardId].
  /// Again -> interval 0 (due today). Lapse = Again on a card last reviewed on an earlier day.
  /// [bacDay] (an estimate): the due day is capped at bac day - 14 and spread (bac_cap.dart, advisor 17 Dec).
  ({FsrsCard card, int interval}) review(FsrsCard? card, Grade g, int today, {int? cardId, int? bacDay}) {
    double s2, d2;
    int reps, lapses, id;
    if (card == null) {
      s2 = initStability(g);
      d2 = initDifficulty(g);
      reps = 1;
      lapses = 0;
      id = cardId ?? 0;
    } else {
      final t = math.max(0, today - card.last);
      if (t < 1) {
        s2 = shortTermStability(card.s, g);
      } else {
        final r = retrievability(t, card.s);
        s2 = g == Grade.again ? forgetStability(card.d, card.s, r) : recallStability(card.d, card.s, r, g);
      }
      d2 = nextDifficulty(card.d, g);
      reps = card.reps + 1;
      lapses = card.lapses + ((g == Grade.again && t >= 1) ? 1 : 0);
      id = card.id;
    }
    s2 = math.max(s2, stabilityMin);
    var ivl = g == Grade.again ? 0 : intervalDays(s2);
    if (ivl > 0 && bacDay != null) ivl = bacCapDue(id, today + ivl, today, bacDay) - today;
    return (
      card: FsrsCard(id: id, s: s2, d: d2, due: today + ivl, last: today, reps: reps, lapses: lapses),
      interval: ivl,
    );
  }
}
