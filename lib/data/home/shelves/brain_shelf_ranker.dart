import '../../../ui/fhemt/tokens.dart' show FSubject;
import 'shelf_model.dart';
import 'shelf_ranker.dart';

/// What the brain tells the Home order (stage 3a, BRAIN_STAGE34_DESIGN.md).
/// Everything comes from today's plan on the phone: no network call.
class BrainHomeSignals {
  const BrainHomeSignals({this.dueToday = 0, this.weakSubjects = const [], this.videos = false});

  /// FSRS cards due today that are not reviewed yet (0 = plan done or none).
  final int dueToday;

  /// Subjects with weak + ready skills, weakest first (skills x coefficient).
  final List<FSubject> weakSubjects;

  /// The video slot: hidden until videos exist (PlanParams.videos, off).
  final bool videos;
}

/// Home order `brain_v1`. Starts from [SimpleRulesRanker]'s order and keeps
/// its hard rules (filters, chips, "not now", hidden shelves), then moves
/// shelves by fixed rules:
/// 1. the plan card / hero stays first;
/// 2. "review before you forget" moves up when cards are due today (1 slot
///    from 1 card, 2 from 4, 3 from 10), never above the hero;
/// 3. shelves of the weakest subjects move above the other subject shelves;
/// 4. evening: tonight's Night Battle keeps its slot;
/// 5. the video slot stays hidden until videos exist.
/// No shelf moves more than [maxMove] slots from SimpleRulesRanker's order;
/// if a rule would break that, the safer order is used (in the end:
/// SimpleRulesRanker's exactly). Only the "For you" chip is re-ordered.
/// Pure and deterministic.
class BrainShelfRanker implements ShelfRanker {
  const BrainShelfRanker(this.signals, {this.base = const SimpleRulesRanker()});

  final BrainHomeSignals signals;
  final SimpleRulesRanker base;

  static const maxMove = 3;

  /// A video shelf (none exist yet; the slot is kept for later).
  static bool isVideo(HomeShelfV2 s) =>
      s.id.startsWith('video') || (s.embed?.startsWith('video') ?? false);

  /// Slots "review before you forget" moves up for [due] cards.
  static int reviewLift(int due) => due >= 10 ? 3 : due >= 4 ? 2 : due >= 1 ? 1 : 0;

  @override
  List<HomeShelfV2> rank(List<HomeShelfV2> candidates, ShelfContext ctx) {
    final simple = [
      for (final s in base.rank(candidates, ctx))
        if (signals.videos || !isVideo(s)) s,
    ];
    if (ctx.chip != HomeChip.forYou || simple.length < 2) return simple;
    for (final full in [true, false]) {
      final out = _move(simple, ctx, weak: full);
      if (_safe(simple, out, ctx)) return out;
    }
    return simple;
  }

  List<HomeShelfV2> _move(List<HomeShelfV2> simple, ShelfContext ctx, {required bool weak}) {
    final at = {for (var i = 0; i < simple.length; i++) simple[i]: i};
    final target = <HomeShelfV2, double>{for (final s in simple) s: at[s]!.toDouble()};
    // 3. weak subjects: the subject shelves' slots, weakest subject first
    if (weak && signals.weakSubjects.isNotEmpty) {
      bool movable(HomeShelfV2 s) =>
          s.subject != null &&
          s.kind != ShelfKind.hero &&
          s.kind != ShelfKind.event &&
          s.kind != ShelfKind.reviewSoon;
      final subj = [for (final s in simple) if (movable(s)) s];
      int rankOf(HomeShelfV2 s) {
        final i = signals.weakSubjects.indexOf(s.subject!);
        return i < 0 ? signals.weakSubjects.length : i;
      }

      final sorted = [...subj]..sort((a, b) {
        final c = rankOf(a).compareTo(rankOf(b));
        return c != 0 ? c : at[a]!.compareTo(at[b]!);
      });
      for (var i = 0; i < subj.length; i++) {
        final s = sorted[i];
        final slot = at[subj[i]]!;
        // a shelf moves at most maxMove slots (the safety check below repeats it)
        target[s] = slot.clamp(at[s]! - maxMove, at[s]! + maxMove).toDouble() + i / 1000;
      }
    }
    // 2. due reviews up, never above the hero
    final lift = reviewLift(signals.dueToday);
    if (lift > 0) {
      for (final s in simple) {
        if (s.kind != ShelfKind.reviewSoon) continue;
        final heroAt = simple.first.kind == ShelfKind.hero ? 1 : 0;
        target[s] = (at[s]! - lift).clamp(heroAt, at[s]!) - 0.5;
      }
    }
    // 1. + 4. pinned: the hero, and tonight's Night Battle in the evening
    bool pinned(HomeShelfV2 s) => s.kind == ShelfKind.hero || (ctx.evening && s.kind == ShelfKind.event);
    final free = [for (final s in simple) if (!pinned(s)) s]
      ..sort((a, b) {
        final c = target[a]!.compareTo(target[b]!);
        return c != 0 ? c : at[a]!.compareTo(at[b]!);
      });
    final out = <HomeShelfV2>[...free];
    for (final s in simple) {
      if (pinned(s)) out.insert(at[s]!.clamp(0, out.length), s);
    }
    return out;
  }

  /// Same shelves, hero first, evening Night Battle in place, nothing moved more than [maxMove].
  static bool _safe(List<HomeShelfV2> simple, List<HomeShelfV2> out, ShelfContext ctx) {
    if (out.length != simple.length) return false;
    for (var i = 0; i < simple.length; i++) {
      final j = out.indexOf(simple[i]);
      if (j < 0 || (j - i).abs() > maxMove) return false;
      if (simple[i].kind == ShelfKind.hero && j != i) return false;
      if (ctx.evening && simple[i].kind == ShelfKind.event && j != i) return false;
    }
    return true;
  }
}
