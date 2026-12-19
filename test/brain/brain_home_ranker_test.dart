// Brain V1 stage 3a: the brain Home order (BrainShelfRanker) + its switch
// (SQL 169 brain_home_config). Pure rules, test data only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/brain/planner.dart';
import 'package:kampuslink/data/brain/brain_config.dart';
import 'package:kampuslink/data/brain/brain_home.dart';
import 'package:kampuslink/data/brain/brain_plan_service.dart';
import 'package:kampuslink/data/home/shelves/brain_shelf_ranker.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/data/home/shelves/shelf_ranker.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

ShelfItem item(String id, {FSubject? subject}) => ShelfItem(id: id, title: id, subject: subject);

HomeShelfV2 shelf(String id, ShelfKind kind, {FSubject? subject, String? embed, bool empty = false}) => HomeShelfV2(
  id: id,
  kind: kind,
  items: empty ? const [] : [item('$id-1', subject: subject)],
  subject: subject,
  embed: embed,
  data: kind == ShelfKind.hero ? const {'title': 'plan'} : const {},
);

final noon = DateTime(2026, 12, 15, 12);
final evening = DateTime(2026, 12, 15, 19);
const simple = SimpleRulesRanker();
List<String> ids(List<HomeShelfV2> l) => [for (final s in l) s.id];

final all = [
  shelf('hero', ShelfKind.hero, empty: true),
  shelf('picks', ShelfKind.quickPicks),
  shelf('cards', ShelfKind.tallCards),
  shelf('fix', ShelfKind.listRows),
  shelf('continue', ShelfKind.continueRow),
  shelf('ready', ShelfKind.readyToLearn),
  shelf('review', ShelfKind.reviewSoon),
  shelf('nb', ShelfKind.event, embed: 'nb', empty: true),
  shelf('subj-math', ShelfKind.progress, subject: FSubject.maths),
  shelf('subj-phy', ShelfKind.progress, subject: FSubject.physics),
  shelf('papers-svt', ShelfKind.bacPapers, subject: FSubject.svt),
  shelf('friends', ShelfKind.friendsLeague, embed: 'league', empty: true),
  shelf('seasonal-svt', ShelfKind.seasonal, subject: FSubject.svt),
];

void moveCheck(List<HomeShelfV2> base, List<HomeShelfV2> out) {
  expect(ids(out).toSet(), ids(base).toSet(), reason: 'same shelves');
  for (var i = 0; i < base.length; i++) {
    final j = ids(out).indexOf(base[i].id);
    expect((j - i).abs() <= BrainShelfRanker.maxMove, isTrue, reason: '${base[i].id} moved ${j - i}');
  }
}

PlanCardState plan({int due = 0, bool done = false, Map<int, double> weak = const {}}) => PlanCardState(
  plan: TodayPlan(
    day: 100,
    moduleId: 3014,
    plan: DailyPlan(
      minutes: 15,
      short: false,
      finishS: 900,
      blocks: [if (due > 0) PlanBlock(kind: 'review', budgetS: 300, due: due), PlanBlock(kind: 'practice', budgetS: 600)],
    ),
    computedAtMs: 0,
    weak: weak,
  ),
  chosenMinutes: 15,
  doneToday: done,
  extrasToday: 0,
  placementOffer: false,
  bacEstimate: true,
);

class _HomeSwitch extends BrainHomeSwitch {
  _HomeSwitch(this.c);
  final BrainHomeConfig c;
  @override
  BrainHomeConfig build() => c;
}

class _Plan extends BrainPlanController {
  _Plan(this.p);
  final PlanCardState? p;
  @override
  Future<PlanCardState?> build() async => p;
}

void main() {
  group('BrainShelfRanker', () {
    test('no signals = SimpleRulesRanker exactly (noon, evening, new student)', () {
      for (final ctx in [
        ShelfContext(now: noon),
        ShelfContext(now: evening),
        ShelfContext(now: noon, newStudent: true),
      ]) {
        expect(ids(const BrainShelfRanker(BrainHomeSignals()).rank(all, ctx)), ids(simple.rank(all, ctx)));
      }
    });

    test('due reviews move up 1 / 2 / 3 slots, never above the hero', () {
      final ctx = ShelfContext(now: noon);
      final base = simple.rank(all, ctx);
      final at = ids(base).indexOf('review');
      for (final (due, lift) in [(1, 1), (4, 2), (9, 2), (10, 3), (80, 3)]) {
        final out = BrainShelfRanker(BrainHomeSignals(dueToday: due)).rank(all, ctx);
        expect(ids(out).indexOf('review'), at - lift, reason: '$due due');
        expect(out.first.id, 'hero');
        moveCheck(base, out);
      }
      // only the hero and review: review stays right after the hero
      final two = [shelf('review', ShelfKind.reviewSoon), shelf('hero', ShelfKind.hero, empty: true)];
      expect(ids(const BrainShelfRanker(BrainHomeSignals(dueToday: 50)).rank(two, ShelfContext(now: noon))), ['hero', 'review']);
    });

    test('weak subjects move above the other subject shelves (max 3 slots)', () {
      final ctx = ShelfContext(now: noon);
      final base = simple.rank(all, ctx);
      final out = BrainShelfRanker(BrainHomeSignals(weakSubjects: [FSubject.svt])).rank(all, ctx);
      final subj = [for (final s in out) if (s.subject != null) s.id];
      expect(subj.first, 'papers-svt');
      expect(ids(out).indexOf('papers-svt') < ids(base).indexOf('papers-svt'), isTrue);
      moveCheck(base, out);
      expect(out.first.id, 'hero');
      // physics weaker than maths: physics shelf before maths
      final out2 = BrainShelfRanker(BrainHomeSignals(weakSubjects: [FSubject.physics, FSubject.maths])).rank(all, ctx);
      expect(ids(out2).indexOf('subj-phy') < ids(out2).indexOf('subj-math'), isTrue);
      moveCheck(base, out2);
    });

    test('evening: tonight\'s Night Battle keeps its slot; hero first', () {
      final ctx = ShelfContext(now: evening);
      final base = simple.rank(all, ctx);
      final out = BrainShelfRanker(
        BrainHomeSignals(dueToday: 30, weakSubjects: [FSubject.svt, FSubject.physics]),
      ).rank(all, ctx);
      expect(ids(out).indexOf('nb'), ids(base).indexOf('nb'));
      expect(out.first.id, 'hero');
      moveCheck(base, out);
    });

    test('hidden stays hidden, chips keep the simple order, video slot hidden until videos exist', () {
      final hidden = ShelfContext(now: noon, hidden: {'review-1'});
      final out = const BrainShelfRanker(BrainHomeSignals(dueToday: 20)).rank(all, hidden);
      expect(ids(out).contains('review'), isFalse);
      final chip = ShelfContext(now: noon, chip: HomeChip.subject(FSubject.svt));
      expect(
        ids(const BrainShelfRanker(BrainHomeSignals(dueToday: 20, weakSubjects: [FSubject.svt])).rank(all, chip)),
        ids(simple.rank(all, chip)),
      );
      final withVideo = [...all, shelf('videos', ShelfKind.listRows)];
      expect(ids(const BrainShelfRanker(BrainHomeSignals()).rank(withVideo, ShelfContext(now: noon))).contains('videos'), isFalse);
      expect(
        ids(const BrainShelfRanker(BrainHomeSignals(videos: true)).rank(withVideo, ShelfContext(now: noon))).contains('videos'),
        isTrue,
      );
    });

    test('many random shelf lists: never more than 3 slots, hero first, deterministic', () {
      final kinds = ShelfKind.values.where((k) => k != ShelfKind.legacy && k != ShelfKind.hero).toList();
      final subs = [FSubject.maths, FSubject.physics, FSubject.svt, FSubject.chemistry, null];
      for (var seed = 0; seed < 300; seed++) {
        final list = <HomeShelfV2>[
          shelf('hero', ShelfKind.hero, empty: true),
          for (var i = 0; i < 4 + seed % 9; i++)
            shelf('s$i', kinds[(seed * 7 + i * 3) % kinds.length], subject: subs[(seed + i) % subs.length]),
        ];
        final ctx = ShelfContext(now: seed.isEven ? noon : evening);
        final sig = BrainHomeSignals(
          dueToday: seed % 13,
          weakSubjects: [subs[seed % 4]!, subs[(seed + 1) % 4]!],
        );
        final base = simple.rank(list, ctx);
        final out = BrainShelfRanker(sig).rank(list, ctx);
        moveCheck(base, out);
        if (base.isNotEmpty && base.first.kind == ShelfKind.hero) expect(out.first.id, base.first.id);
        expect(ids(BrainShelfRanker(sig).rank(list, ctx)), ids(out));
      }
    });
  });

  group('signals + switch', () {
    test('signals from today\'s plan: due (0 when done), weakest subjects first', () {
      expect(brainHomeSignalsOf(null).dueToday, 0);
      final s = brainHomeSignalsOf(plan(due: 7, weak: {3004: 5.0, 3001: 12.0, 3002: 0.0, 3014: 3.0}));
      expect(s.dueToday, 7);
      expect(s.weakSubjects, [FSubject.svt, FSubject.maths]);
      expect(brainHomeSignalsOf(plan(due: 7, done: true)).dueToday, 0);
    });

    test('TodayPlan keeps weak in its cached copy; an old copy has none', () {
      final p = plan(weak: {3004: 2.5}).plan;
      expect(TodayPlan.fromJson(p.toJson())!.weak, {3004: 2.5});
      final old = Map<String, Object?>.from(p.toJson())..remove('weak');
      expect(TodayPlan.fromJson(old)!.weak, isEmpty);
    });

    test('server answer: only ok + enabled + "on" turns it on', () {
      final now = DateTime(2026, 12, 18);
      expect(BrainHomeConfig.fromAnswer({'ok': true, 'enabled': true, 'home_ranker': 'on'}, 'u1', now).on, isTrue);
      for (final r in [
        {'ok': true, 'enabled': false, 'home_ranker': 'on'},
        {'ok': true, 'enabled': true, 'home_ranker': 'off'},
        {'ok': false, 'error': 'signed_out', 'home_ranker': 'off'},
        <String, dynamic>{},
      ]) {
        expect(BrainHomeConfig.fromAnswer(r, 'u1', now).on, isFalse, reason: '$r');
      }
      final c = BrainHomeConfig.fromJson(BrainHomeConfig.fromAnswer({'ok': true, 'enabled': true, 'home_ranker': 'on'}, 'u1', now).toJson());
      expect(c!.on && c.userId == 'u1', isTrue);
    });

    ProviderContainer box({required bool brain, required bool home, PlanCardState? p}) => ProviderContainer(
      overrides: [
        brainEnabledProvider.overrideWithValue(brain),
        brainHomeSwitchProvider.overrideWith(() => _HomeSwitch(BrainHomeConfig(homeRanker: home ? 'on' : 'off', userId: 'u1'))),
        brainPlanProvider.overrideWith(() => _Plan(p)),
      ],
    );

    test('shelfRankerProvider: SimpleRulesRanker unless brain on AND home_ranker on', () async {
      for (final (brain, home) in [(false, false), (false, true), (true, false)]) {
        final c = box(brain: brain, home: home);
        expect(c.read(shelfRankerProvider), isA<SimpleRulesRanker>(), reason: 'brain $brain home $home');
        c.dispose();
      }
      final c = box(brain: true, home: true, p: plan(due: 12));
      await c.read(brainPlanProvider.future);
      final r = c.read(shelfRankerProvider);
      expect(r, isA<BrainShelfRanker>());
      expect((r as BrainShelfRanker).signals.dueToday, 12);
      expect(planParams.videos, isFalse);
      c.dispose();
    });
  });
}
