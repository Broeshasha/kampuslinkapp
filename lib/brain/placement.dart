// Brain V1 stage 2: the 10-question placement (spec section 11). Pure Dart port of tools/brain/brain_plan.py.
// Vectors: tools/brain/vectors/placement.json.
import 'dart:math' as math;

import 'elo.dart';
import 'fsrs.dart' show roundHalfUp;

const int placementN = 10;
const double placementK = 0.6;
const double placementTheta = 2.5;
const double placementShrink = 0.7;
const double placementResultMax = 1.5;
const int placementMainCoef = 3;

/// coefs: [(subject, bac coefficient)] in the stream order. Only the main subjects (coef >= 3; all when none).
/// num: the official coefficients come as numbers (Python float), e.g. from subjectCoefs.
Map<String, int> placementAllocate(List<(String, num)> coefs, {int n = placementN, int mainCoef = placementMainCoef}) {
  var cs = [for (final c in coefs) if (c.$2 > 0) c];
  if (cs.any((c) => c.$2 >= mainCoef)) cs = [for (final c in cs) if (c.$2 >= mainCoef) c];
  if (cs.isEmpty) return {};
  num total = 0;
  for (final c in cs) {
    total += c.$2;
  }
  final base = <String, int>{for (final c in cs) c.$1: (n * c.$2 / total).floor()};
  if (n >= cs.length) {
    for (final c in cs) {
      base[c.$1] = math.max(1, base[c.$1]!);
    }
  }
  var left = n;
  for (final v in base.values) {
    left -= v;
  }
  final rema = [
    for (var i = 0; i < cs.length; i++)
      (-(n * cs[i].$2 / total - (n * cs[i].$2 / total).floor()), i, cs[i].$1),
  ]..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      if (c != 0) return c;
      final d = a.$2.compareTo(b.$2);
      return d != 0 ? d : a.$3.compareTo(b.$3);
    });
  var i = 0;
  while (left > 0) {
    final s = rema[i % rema.length].$3;
    base[s] = base[s]! + 1;
    left--;
    i++;
  }
  while (left < 0) {
    // the biggest allocation, last in order first (Python max over reversed keeps the first max seen)
    String? best;
    for (final c in cs.reversed) {
      if (best == null || base[c.$1]! > base[best]!) best = c.$1;
    }
    base[best!] = base[best]! - 1;
    left++;
  }
  return base;
}

class PlacementQuestion {
  const PlacementQuestion({required this.id, this.cluster, this.skill, this.difficulty, this.subject = '', this.data});
  final String id;
  final String? cluster;
  final String? skill;
  final int? difficulty;
  final String subject;

  /// The full question as published (stem, options, answer) for the screen.
  final Map<String, dynamic>? data;

  PlacementQuestion withSubject(String s) =>
      PlacementQuestion(id: id, cluster: cluster, skill: skill, difficulty: difficulty, subject: s, data: data);
}

class _Asked {
  const _Asked(this.cluster, [this.id, this.correct]);
  final String? cluster;
  final String? id;
  final bool? correct;
}

/// Adaptive placement. bank: {subject: [questions in bank order]}.
class Placement {
  Placement(List<(String, num)> coefs, this.bank, {int n = placementN})
      : order = [for (final c in coefs) if (c.$2 > 0 && (bank[c.$1]?.isNotEmpty ?? false)) c.$1] {
    alloc = placementAllocate([for (final c in coefs) if (order.contains(c.$1)) c], n: n);
    for (final s in order) {
      level[s] = 2;
      theta[s] = 0.0;
      _asked[s] = [];
    }
  }

  final Map<String, List<PlacementQuestion>> bank;
  final List<String> order;
  late final Map<String, int> alloc;
  final Map<String, int> level = {};
  final Map<String, double> theta = {};
  final Map<String, List<_Asked>> _asked = {};
  final Set<String> used = {};
  bool skipped = false;

  int get answered => used.length;
  int get total {
    var t = 0;
    for (final v in alloc.values) {
      t += v;
    }
    return t;
  }

  bool done() => skipped || order.every((s) => _asked[s]!.length >= (alloc[s] ?? 0));

  PlacementQuestion? next() {
    if (done()) return null;
    String? best;
    List<num>? bestKey;
    for (var i = 0; i < order.length; i++) {
      final s = order[i];
      final a = alloc[s] ?? 0;
      if (a == 0 || _asked[s]!.length >= a) continue;
      final key = [-((a - _asked[s]!.length) / a), i];
      if (bestKey == null || key[0] < bestKey[0] || (key[0] == bestKey[0] && key[1] < bestKey[1])) {
        best = s;
        bestKey = key;
      }
    }
    final s = best!;
    final lv = level[s]!;
    final clustersUsed = <String?, int>{};
    for (final q in _asked[s]!) {
      clustersUsed[q.cluster] = (clustersUsed[q.cluster] ?? 0) + 1;
    }
    final list = bank[s]!;
    PlacementQuestion? q;
    List<num>? qKey;
    for (var idx = 0; idx < list.length; idx++) {
      final c = list[idx];
      if (used.contains(c.id)) continue;
      final d = c.difficulty ?? 2;
      final key = [(d - lv).abs(), d > lv ? 1 : 0, clustersUsed[c.cluster] ?? 0, idx];
      final prev = qKey;
      var better = prev == null;
      if (prev != null) {
        for (var k = 0; k < key.length; k++) {
          if (key[k] != prev[k]) {
            better = key[k] < prev[k];
            break;
          }
        }
      }
      if (better) {
        q = c;
        qKey = key;
      }
    }
    if (q == null) {
      while (_asked[s]!.length < alloc[s]!) {
        _asked[s]!.add(const _Asked(null));
      }
      return next();
    }
    return q.withSubject(s);
  }

  void record(PlacementQuestion q, bool correct) {
    final s = q.subject;
    used.add(q.id);
    _asked[s]!.add(_Asked(q.cluster, q.id, correct));
    final b = bFromDifficulty(q.difficulty);
    final th = theta[s]! + placementK * ((correct ? 1.0 : 0.0) - pSuccess(theta[s]!, b));
    theta[s] = th.clamp(-placementTheta, placementTheta).toDouble();
    level[s] = correct ? math.min(3, level[s]! + 1) : math.max(1, level[s]! - 1);
  }

  void skip() => skipped = true;

  /// {subject: start theta} for subjects with at least one answer (4 decimals).
  Map<String, double> result() {
    final out = <String, double>{};
    for (final s in order) {
      if (_asked[s]!.any((a) => a.id != null)) {
        final th = (placementShrink * theta[s]!).clamp(-placementResultMax, placementResultMax).toDouble();
        out[s] = roundHalfUp(th * 10000) / 10000.0;
      }
    }
    return out;
  }
}

/// Every skill of the subject without real data (n < 2) starts at theta with weight n = 1.
/// recheck (trimester): skills with n < 4 move halfway to the new theta; n kept (at least 1).
Map<String, SkillRating> applyPlacement(
    Map<String, SkillRating> states, Iterable<String> skills, double theta, int today, {bool recheck = false}) {
  for (final s in skills) {
    final r = states[s];
    final th = r?.theta ?? 0.0, n = r?.n ?? 0.0;
    if (!recheck) {
      if (n < 2) states[s] = SkillRating(theta: theta, n: 1.0, lastDay: today);
    } else if (n < 4) {
      states[s] = SkillRating(theta: 0.5 * th + 0.5 * theta, n: math.max(n, 1.0), lastDay: today);
    }
  }
  return states;
}

/// School trimester: Sep-Dec = T1 of that school year, Jan-Mar = T2, Apr-Aug = T3.
(int, int) trimesterOf(int year, int month) {
  if (month >= 9) return (year, 1);
  return month <= 3 ? (year - 1, 2) : (year - 1, 3);
}

bool recheckAllowed((int, int)? lastYm, (int, int) todayYm) {
  if (lastYm == null) return false;
  return trimesterOf(lastYm.$1, lastYm.$2) != trimesterOf(todayYm.$1, todayYm.$2);
}
