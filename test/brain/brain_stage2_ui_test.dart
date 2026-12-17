// Brain V1 stage 2 in the app: nothing when the switch is off, a session
// ends at the finish line, "a bit more" at most 2 a day, the placement is
// skippable, the skill map has no red and no numbers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/placement.dart';
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/brain/planner.dart';
import 'package:kampuslink/brain/skill_levels.dart';
import 'package:kampuslink/data/brain/brain_config.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/brain/brain_plan_service.dart';
import 'package:kampuslink/features/brain/placement_page.dart';
import 'package:kampuslink/features/brain/plan_card.dart';
import 'package:kampuslink/features/brain/skill_map_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';

import 'plan_vectors_test.dart' show ctxOf;

Widget host(Widget child, {bool brainOn = false}) => ProviderScope(
      overrides: [brainEnabledProvider.overrideWithValue(brainOn)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

PlanCardState cardState({bool done = false, int extras = 0}) => PlanCardState(
      plan: TodayPlan(
        day: 100,
        moduleId: 3013,
        plan: DailyPlan(
          minutes: 15,
          short: false,
          finishS: 900,
          blocks: [PlanBlock(kind: 'review', budgetS: 300), PlanBlock(kind: 'practice', budgetS: 600)],
          bac: const BacLine(weeks: 24, estimate: true),
        ),
        computedAtMs: 0,
      ),
      chosenMinutes: 15,
      doneToday: done,
      extrasToday: extras,
      placementOffer: false,
      bacEstimate: true,
    );

bool isReddish(Color c) {
  final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
  return r > 150 && r > g + 60 && r > b + 60;
}

void main() {
  group('switch off', () {
    testWidgets('no plan card, no skill map button', (t) async {
      await t.pumpWidget(host(const Column(children: [BrainPlanCard(), SkillMapButton(moduleId: 3013)])));
      await t.pump();
      expect(find.byKey(const ValueKey('brain-plan-card')), findsNothing);
      expect(find.byKey(const ValueKey('skill-map-button')), findsNothing);
      expect(find.byType(IconButton), findsNothing);
    });
  });

  group('plan card', () {
    testWidgets('finish line, estimate bac line with Hide, no countdown words', (t) async {
      var hidden = false;
      await t.pumpWidget(host(BrainPlanCardView(
        state: cardState(),
        moduleName: 'Chemistry',
        onStart: () {},
        onMinutes: (_) {},
        onHideBac: () => hidden = true,
      )));
      expect(find.byKey(const ValueKey('brain-plan-card')), findsOneWidget);
      expect(find.textContaining('15'), findsWidgets);
      expect(find.byKey(const ValueKey('brain-bac-line')), findsOneWidget);
      final all = t.widgetList<Text>(find.byType(Text)).map((x) => x.data ?? '').join(' ').toLowerCase();
      for (final bad in ['streak', 'lose', 'left!', 'hurry', 'weak']) {
        expect(all.contains(bad), isFalse, reason: bad);
      }
      await t.tap(find.byKey(const ValueKey('brain-bac-hide')));
      expect(hidden, isTrue);
    });

    testWidgets('"a bit more" shown until 2 a day, then gone', (t) async {
      for (final (extras, shown) in [(0, true), (1, true), (2, false)]) {
        await t.pumpWidget(host(BrainPlanCardView(
          state: cardState(done: true, extras: extras),
          moduleName: '',
          onStart: () {},
          onMinutes: (_) {},
          onHideBac: () {},
          onMore: extraAllowed(extras) ? () {} : null,
        )));
        expect(find.byKey(const ValueKey('brain-plan-more')), shown ? findsOneWidget : findsNothing, reason: '$extras');
      }
    });
  });

  test('"a bit more": at most 2 a day, counted per day', () {
    final st = BrainPlanState.empty();
    expect(extraAllowed(st.extrasOn(5)), isTrue);
    st.addExtra(5);
    expect(extraAllowed(st.extrasOn(5)), isTrue);
    st.addExtra(5);
    expect(extraAllowed(st.extrasOn(5)), isFalse);
    expect(extraAllowed(st.extrasOn(6)), isTrue);
    final (_, s) = extraBlocks();
    expect(s, 300);
  });

  test('"make it longer": at most once a week', () {
    final st = BrainPlanState.empty();
    expect(st.longerOffer(10), isTrue);
    st.longerAnswered(10, longer: false);
    expect(st.longerOffer(16), isFalse);
    expect(st.longerOffer(17), isTrue);
    st.longerAnswered(17, longer: true);
    expect(st.longerOn(17), isTrue);
    expect(st.longerOn(18), isFalse);
  });

  test('a session ends at the finish line', () {
    final v = jsonDecode(File('tools/brain/vectors/picker.json').readAsStringSync()) as Map<String, dynamic>;
    final ctx = ctxOf(v['fixture'] as Map<String, dynamic>);
    final ses = PlanSession(ctx, [PlanBlock(kind: 'practice', budgetS: 240)], 240);
    var n = 0;
    while (true) {
      final pk = ses.next();
      if (pk == null) break;
      ses.record(pk, correct: true, timeMs: 30000);
      expect(++n, lessThan(100), reason: 'the session must stop');
    }
    expect(n, greaterThan(0));
    expect(ses.next(), isNull);
    expect(ses.elapsed, lessThanOrEqualTo(240 + planParams.graceS + 120));
  });

  group('placement', () {
    List<PlacementSubject> subjects() => [
          PlacementSubject('chem', 5, const [3013], [
            for (var i = 0; i < 12; i++)
              PlacementQuestion(id: 'chem:$i', cluster: 'c${i % 3}', difficulty: 1 + i % 3, data: {
                'prompt': {'en': 'Question $i'},
                'options': [
                  {'en': 'right'},
                  {'en': 'wrong'},
                ],
                'correct_index': 0,
              }),
          ]),
        ];

    testWidgets('skippable on the first screen', (t) async {
      await t.pumpWidget(host(Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => PlacementPage(subjectsOverride: subjects()))),
          child: const Text('open'),
        ),
      )));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('placement-skip')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('placement-skip')));
      await t.pumpAndSettle();
      expect(find.byType(PlacementPage), findsNothing);
    });

    testWidgets('skippable mid-way: "start here", never a score', (t) async {
      await t.pumpWidget(host(PlacementPage(subjectsOverride: subjects())));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('placement-start')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('placement-skip')), findsOneWidget);
      await t.tap(find.text('right'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('placement-skip')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('placement-result')), findsOneWidget);
      final all = t.widgetList<Text>(find.byType(Text)).map((x) => x.data ?? '').join(' ');
      expect(RegExp(r'\d').hasMatch(all), isFalse, reason: all);
      expect(all.contains('%'), isFalse);
    });
  });

  testWidgets('skill map: 4 calm colours, no red, no numbers', (t) async {
    await t.pumpWidget(host(const SkillMapView(groups: [
      SkillGroup('Chapter one', [
        SkillDot('Moles', SkillLevel.solid),
        SkillDot('Rates', SkillLevel.learning),
        SkillDot('Ions', SkillLevel.newSkill, ready: true),
      ]),
      SkillGroup('Chapter two', [SkillDot('Acids', SkillLevel.gettingThere)]),
    ])));
    for (final c in skillMapColors.values) {
      expect(isReddish(c), isFalse);
    }
    expect(skillMapColors.length, 4);
    for (final i in t.widgetList<Icon>(find.byType(Icon))) {
      if (i.color != null) expect(isReddish(i.color!), isFalse);
    }
    final all = t.widgetList<Text>(find.byType(Text)).map((x) => x.data ?? '').join(' ');
    expect(RegExp(r'\d').hasMatch(all), isFalse, reason: all);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsNWidgets(2)); // legend + the ready skill
  });
}
