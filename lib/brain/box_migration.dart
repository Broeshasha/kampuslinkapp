// Brain V1: the one-time move from Leitner boxes to FSRS, the box number written back for old app
// versions, and "only the missed skill's cards come back sooner". Spec: docs/claude/BRAIN_V1_SPEC.md section 4.
import 'fsrs.dart';

const List<double> boxStability = [0.5, 1.0, 3.0, 7.0, 14.0];

/// Old Leitner waits in whole days (box 1 was 10 minutes = same day).
const List<int> boxDelayDays = [0, 1, 3, 7, 14];

/// Local calendar day -> brain day (days since 2024-01-01). Uses the date only (DST-safe).
int brainDayOf(DateTime t) {
  final l = t.toLocal();
  return DateTime.utc(l.year, l.month, l.day).difference(DateTime.utc(2024, 1, 1)).inDays;
}

/// Box 1..5 (clamped) -> stability 0.5/1/3/7/14, difficulty 5, due day kept (null -> today).
/// last day: the known last review day, else due - old box wait (never below 0).
/// reps: known, else box - 1. lapses: known, else 0.
FsrsCard migrateBox({
  required int cardId,
  required int box,
  required int? dueDay,
  int? lastDay,
  required int today,
  int? reps,
  int? lapses,
}) {
  final b = box.clamp(1, 5);
  final due = dueDay ?? today;
  final last = lastDay ?? (due - boxDelayDays[b - 1] < 0 ? 0 : due - boxDelayDays[b - 1]);
  return FsrsCard(
    id: cardId,
    s: boxStability[b - 1],
    d: 5.0,
    due: due,
    last: last,
    reps: reps ?? b - 1,
    lapses: lapses ?? 0,
  );
}

/// FSRS interval in days (due day - review day) -> box: 0 -> 1, 1-2 -> 2, 3-6 -> 3, 7-13 -> 4, 14+ -> 5.
int boxFromInterval(int days) {
  if (days <= 0) return 1;
  if (days < 3) return 2;
  if (days < 7) return 3;
  if (days < 14) return 4;
  return 5;
}

/// A wrong quiz answer on [missedSkill]: that skill's reviewed cards due after tomorrow come back tomorrow.
/// Stability and difficulty stay; other skills' cards stay. Returns the new list and the changed ids (sorted).
({List<FsrsCard> cards, List<int> changed}) pullSkillCards(
  List<FsrsCard> cards,
  Map<int, String> cardSkill,
  String missedSkill,
  int today,
) {
  final changed = <int>[];
  final out = [
    for (final c in cards)
      if (cardSkill[c.id] == missedSkill && c.due > today + 1) ...[
        c.copyWith(due: today + 1),
      ] else
        c,
  ];
  for (var i = 0; i < cards.length; i++) {
    if (out[i].due != cards[i].due) changed.add(cards[i].id);
  }
  changed.sort();
  return (cards: out, changed: changed);
}
