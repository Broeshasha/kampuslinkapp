import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/fhemt/tokens.dart' show FSubject;
import '../../brain/brain_home.dart' show brainShelfRankerProvider;
import 'shelf_model.dart';

/// What the ranker knows about the student right now. Everything comes from
/// the phone (or the cached home.json); nothing is guessed.
class ShelfContext {
  const ShelfContext({
    required this.now,
    this.chip = HomeChip.forYou,
    this.planSubject,
    this.nbSubject,
    this.unread = const {},
    this.recentOpens = const {},
    this.hidden = const {},
    this.newStudent = false,
  });

  final DateTime now;

  /// The selected chip (filters the whole Home).
  final HomeChip chip;

  /// Today's plan subject (hero) and tonight's Night Battle subject.
  final FSubject? planSubject, nbSubject;

  /// Unread posts per channel id (ChannelUnreadSource).
  final Map<String, int> unread;

  /// Item id -> last time the student opened it from Home.
  final Map<String, DateTime> recentOpens;

  /// Items the student said "not now" to (still hidden).
  final Set<String> hidden;
  final bool newStudent;

  int get totalUnread => unread.values.fold(0, (a, b) => a + (b > 0 ? b : 0));

  /// Evening (Algiers): tonight's Night Battle moves up.
  bool get evening => now.hour >= 17;
}

/// Orders the Home. The screen only draws what [rank] returns, in that
/// order, so a learning "brain" (per-student recommendations, server or
/// on the phone) can replace [SimpleRulesRanker] without touching the
/// screen. Contract:
/// - input: every candidate shelf (local + server, already merged) + the
///   student's context;
/// - output: the shelves to draw, top to bottom, items already filtered
///   (chip, "not now") and ordered; shelves without real content removed.
abstract interface class ShelfRanker {
  List<HomeShelfV2> rank(List<HomeShelfV2> candidates, ShelfContext ctx);
}

/// Today's simple rules (brief B, channels brief C):
/// hero · quick picks · [channels when something is unread] · 2-minute cards ·
/// fix your mistakes · continue · ready to learn · review before you forget ·
/// tonight's Night Battle · your subjects · bac papers · [channels when
/// nothing is unread] · friends and league · saved · seasonal · old shelves.
/// Evening: tonight's Night Battle right after the hero. New student: the
/// spotlight (first match) right after the hero. Server hints: `weight`
/// moves a shelf up to 3 slots, `position` puts it at that slot (the hero
/// stays first).
class SimpleRulesRanker implements ShelfRanker {
  const SimpleRulesRanker();

  static double baseSlot(HomeShelfV2 s, ShelfContext ctx) => switch (s.kind) {
    ShelfKind.hero => 0,
    ShelfKind.spotlight => ctx.newStudent ? 0.5 : 5.5,
    ShelfKind.event => ctx.evening ? 0.7 : 8,
    ShelfKind.quickPicks => 1,
    ShelfKind.channels => _unreadIn(s, ctx) > 0 ? 2 : 11,
    ShelfKind.tallCards => 3,
    ShelfKind.listRows => 4,
    ShelfKind.continueRow => 5,
    ShelfKind.readyToLearn => 6,
    ShelfKind.reviewSoon => 7,
    ShelfKind.progress => 9,
    ShelfKind.bacPapers => 10,
    ShelfKind.friendsLeague => 12,
    ShelfKind.saved => 12.5,
    ShelfKind.seasonal => 13,
    ShelfKind.legacy => 14,
  };

  static int _unreadIn(HomeShelfV2 s, ShelfContext ctx) {
    var n = 0;
    for (final it in s.items) {
      n += it.unread ?? 0;
    }
    return n;
  }

  @override
  List<HomeShelfV2> rank(List<HomeShelfV2> candidates, ShelfContext ctx) {
    final kept = <HomeShelfV2>[];
    for (final s in candidates) {
      final f = filterShelf(s, ctx);
      if (f != null) kept.add(f);
    }
    final order = <HomeShelfV2, double>{};
    for (var i = 0; i < kept.length; i++) {
      final s = kept[i];
      final w = s.kind == ShelfKind.hero ? 0 : (s.hint?.weight ?? 0);
      // the list's own order breaks ties (server order kept)
      order[s] = baseSlot(s, ctx) - w * 3 + i / 1000;
    }
    final sorted = [...kept]..sort((a, b) => order[a]!.compareTo(order[b]!));
    // position hints last: taken out, then put at their slot
    final pinned = [
      for (final s in sorted)
        if (s.kind != ShelfKind.hero && s.hint?.position != null) s,
    ]..sort((a, b) => a.hint!.position!.compareTo(b.hint!.position!));
    final out = [
      for (final s in sorted)
        if (!pinned.contains(s)) s,
    ];
    final heroFirst = out.isNotEmpty && out.first.kind == ShelfKind.hero ? 1 : 0;
    for (final s in pinned) {
      final at = (s.hint!.position! + heroFirst).clamp(heroFirst, out.length);
      out.insert(at, s);
    }
    return out;
  }

  /// The shelf as drawn under [ctx] (chip + "not now"), or null = hidden.
  HomeShelfV2? filterShelf(HomeShelfV2 s, ShelfContext ctx) {
    var items = [
      for (final it in s.items)
        if (!ctx.hidden.contains(it.id)) it,
    ];
    final chip = ctx.chip;
    if (chip == HomeChip.fiveMin) {
      if (!_shortKinds.contains(s.kind)) return null;
      if (s.kind == ShelfKind.hero) {
        final m = s.data['minutes'];
        if (m is int && m > 5) return null;
      }
      items = [
        for (final it in items)
          if (isShort(it)) it,
      ];
    } else if (chip.subject != null) {
      final subj = chip.subject!;
      if (s.kind == ShelfKind.hero ||
          s.kind == ShelfKind.event ||
          s.embed != null && s.items.isEmpty) {
        // a whole-shelf thing: kept only when it is about this subject
        final own = s.subject ??
            (s.kind == ShelfKind.event ? ctx.nbSubject : null) ??
            (s.kind == ShelfKind.hero ? ctx.planSubject : null);
        if (own != subj) return null;
      } else if (s.kind == ShelfKind.legacy ||
          s.kind == ShelfKind.spotlight ||
          s.kind == ShelfKind.seasonal && s.subject != subj) {
        return null;
      } else if (s.subject != subj) {
        items = [
          for (final it in items)
            if (it.subject == subj) it,
        ];
      }
    }
    if (s.kind == ShelfKind.channels) items = orderChannels(items, ctx);
    final out = s.copyWith(items: items);
    if (s.items.isNotEmpty && items.isEmpty) return null;
    return out.hasContent ? out : null;
  }

  static const _shortKinds = {
    ShelfKind.hero,
    ShelfKind.quickPicks,
    ShelfKind.tallCards,
    ShelfKind.listRows,
    ShelfKind.continueRow,
    ShelfKind.readyToLearn,
    ShelfKind.reviewSoon,
    ShelfKind.saved,
  };

  /// Fits in 5 minutes: its own time when known, else a short kind.
  static bool isShort(ShelfItem it) {
    final m = it.minutes;
    if (m != null) return m <= 5;
    return const {
      ItemKind.cards,
      ItemKind.question,
      ItemKind.daily5,
      ItemKind.bot,
      ItemKind.review,
    }.contains(it.kind);
  }

  /// Channels brief C10: unread first, then today's plan subject, then
  /// tonight's Night Battle subject, then most recently opened (then the
  /// newest post).
  static List<ShelfItem> orderChannels(List<ShelfItem> items, ShelfContext ctx) {
    int unreadKey(ShelfItem it) => (it.unread ?? 0) > 0 ? 0 : 1;
    int subjKey(ShelfItem it, FSubject? s) =>
        s != null && it.subject == s ? 0 : 1;
    int ms(DateTime? t) => t?.millisecondsSinceEpoch ?? 0;
    final list = [...items];
    final index = {for (var i = 0; i < items.length; i++) items[i]: i};
    list.sort((a, b) {
      for (final c in [
        unreadKey(a).compareTo(unreadKey(b)),
        subjKey(a, ctx.planSubject).compareTo(subjKey(b, ctx.planSubject)),
        subjKey(a, ctx.nbSubject).compareTo(subjKey(b, ctx.nbSubject)),
        ms(ctx.recentOpens[b.id]).compareTo(ms(ctx.recentOpens[a.id])),
        ms(b.at).compareTo(ms(a.at)),
      ]) {
        if (c != 0) return c;
      }
      return index[a]!.compareTo(index[b]!);
    });
    return list;
  }
}

/// The ranker Home uses: the brain Home order (BrainShelfRanker) only when
/// the brain is on for this account AND brain_settings home_ranker = "on"
/// (SQL 169); otherwise SimpleRulesRanker exactly. The screen does not change.
final shelfRankerProvider = Provider<ShelfRanker>(
  (ref) => ref.watch(brainShelfRankerProvider) ?? const SimpleRulesRanker(),
);
