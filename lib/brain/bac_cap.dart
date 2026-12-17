// Brain V1 bac cap + spread (advisor 17 Dec). Spec: docs/claude/BRAIN_V1_SPEC.md section 3.2.
// Reference: tools/brain/brain_core.py (bac_cap_due, apply_bac_cap). Vectors: tools/brain/vectors/bac_cap.json.
// Days are brain days. The bac day is an ESTIMATE (app_config.bac_date) and may be edited later.
import 'dart:convert';
import 'dart:math' as math;

import 'fsrs.dart';

/// No due day after (bac day - 14).
const int bacCapDays = 14;

/// Capped cards are spread over the 5 weeks before the cap day ...
const int bacSpreadDays = 35;

/// ... and never over fewer than 3 weeks.
const int bacSpreadMinDays = 21;

/// Advisor 17 Dec (evening): never a due day after (bac day - 3).
const int bacLastDueDays = 3;

/// 2^31 - 1.
const int m31 = 2147483647;

/// h = (h * 31 + byte) mod (2^31 - 1) over the UTF-8 bytes; 0 -> 1 (spec 8.1). Products stay below 2^37:
/// exact on the web build too. Lives here like Python's brain_core.hash31 (the bac cap spread uses it; the
/// picker re-exports it from plan_core.dart).
int hash31(String text) {
  var h = 0;
  for (final b in utf8.encode(text)) {
    h = (h * 31 + b) % m31;
  }
  return h == 0 ? 1 : h;
}

/// Old name (stage 1 test); same function.
int bacCapHash31(String text) => hash31(text);

/// A due day after the cap day (bac day - 14) moves to a fixed day of the spread window before the cap day.
/// Window = [lo, cap], lo = max(cap - 34, min(cap - 20, today + (cap - today + 1) ~/ 2)); day = lo +
/// hash31('$cardId') mod (cap - lo + 1). No change without a bac day, when the due day is not after the cap day, or
/// when today is already inside the window (today >= cap - 34: that review was the card's last one before the bac),
/// but even then never a due day after bac day - 3 (advisor 17 Dec, evening): a later due day moves to a fixed day of
/// [max(today + 1, bac day - 13), bac day - 3]. Nothing changes in the last 3 days.
int bacCapDue(int cardId, int due, int today, int? bacDay) => bacCapDueKey('$cardId', due, today, bacDay);

/// [bacCapDue] with the card id as text (the planner keys cards by text id; Python hashes str(card_id)).
int bacCapDueKey(String cardKey, int due, int today, int? bacDay) {
  if (bacDay == null) return due;
  final cap = bacDay - bacCapDays;
  if (due <= cap) return due;
  if (today < cap - bacSpreadDays + 1) {
    final half = today + (cap - today + 1) ~/ 2;
    final lo = math.max(cap - bacSpreadDays + 1, math.min(cap - bacSpreadMinDays + 1, half));
    return lo + hash31(cardKey) % (cap - lo + 1);
  }
  final last = bacDay - bacLastDueDays;
  if (due <= last || today >= last) return due;
  final lo = math.max(today + 1, bacDay - bacCapDays + 1);
  return lo + hash31(cardKey) % (last - lo + 1);
}

/// The bac date was set or edited: re-cap every card. Returns the new list and the changed ids (sorted).
/// Only moves due days earlier; a later bac date leaves cards as they are.
({List<FsrsCard> cards, List<int> changed}) applyBacCap(List<FsrsCard> cards, int today, int? bacDay) {
  final out = <FsrsCard>[];
  final changed = <int>[];
  for (final c in cards) {
    final d = bacCapDue(c.id, c.due, today, bacDay);
    if (d != c.due) {
      out.add(c.copyWith(due: d));
      changed.add(c.id);
    } else {
      out.add(c);
    }
  }
  changed.sort();
  return (cards: out, changed: changed);
}
