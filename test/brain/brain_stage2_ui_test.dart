// Brain V1 stage 2 in the app: nothing when the switch is off, a session
// ends at the finish line, "a bit more" at most 2 a day, the placement is
// skippable, the skill map has no red and no numbers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/providers.dart' show appDatabaseProvider;
import 'package:kampuslink/data/db/app_database.dart';
import 'package:drift/native.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kampuslink/features/brain/brain_session_page.dart';
import 'package:kampuslink/ui/states.dart' show ErrorView;
import 'package:kampuslink/brain/box_migration.dart' show brainDayOf;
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

import 'plan_fixture.dart' show ctxOf;

Widget host(Widget child, {bool brainOn = false}) => ProviderScope(
      overrides: [brainEnabledProvider.overrideWithValue(brainOn)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

PlanCardState cardState({bool done = false, int extras = 0, BacLine bac = const BacLine(weeks: 24, estimate: true)}) =>
    PlanCardState(
      plan: TodayPlan(
        day: 100,
        moduleId: 3013,
        plan: DailyPlan(
          minutes: 15,
          short: false,
          finishS: 900,
          blocks: [PlanBlock(kind: 'review', budgetS: 300), PlanBlock(kind: 'practice', budgetS: 600)],
          bac: bac,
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

  test('"make it longer": BrainPlanState uses the planner rule (one place)', () {
    final st = BrainPlanState.empty();
    for (final d in [10, 16, 17]) {
      expect(st.longerOffer(d), longerOffer(d, true, st.lastLongerOffer));
    }
    st.longerAnswered(10, longer: false);
    for (final d in [11, 16, 17, 30]) {
      expect(st.longerOffer(d), longerOffer(d, true, st.lastLongerOffer));
      expect(longerOffer(d, false, st.lastLongerOffer), isFalse, reason: 'never on a normal plan');
    }
  });

  test("today's answers feed the calm done line (spec 10.4)", () {
    final st = BrainPlanState.empty();
    for (final c in [true, false, false, true, false]) {
      st.addAnswer(5, c);
    }
    expect(st.answersOn(5), [true, false, false, true, false]);
    expect(doneLine(st.answersOn(5)), 'done_calm');
    expect(st.answersOn(6), isEmpty);
    st.addAnswer(6, true);
    expect(st.answersOn(6), [true]); // a new day starts empty
    expect(doneLine(st.answersOn(6)), 'done');
    expect(doneLine(st.answersOn(6), restedToday: true), 'done_calm');
  });

  test('focus credit: planned seconds over the last 14 plans, one plan entry a day', () {
    final st = BrainPlanState.empty();
    for (var d = 1; d <= 20; d++) {
      st.logFocus(d, d.isEven ? 3014 : 3013, 900);
    }
    st.logFocus(20, 3012, 600); // the plan was rebuilt today: replaces today's plan entry
    st.logFocus(20, 3011, 300, extra: true);
    // days 6..19 (14 plans before today)
    final c = st.focusCredit(20);
    expect(c, {'3013': 7 * 900.0, '3014': 7 * 900.0});
    final t = st.focusCredit(20, withToday: true);
    expect(t['3012'], 600);
    expect(t['3011'], 300);
    expect(st.focusLog.where((e) => e.$1 == 20).length, 2);
  });

  test('day plan in the background = buildDayPlan; the card view merges the reviews', () {
    final v = jsonDecode(File('tools/brain/vectors/day.json').readAsStringSync()) as Map<String, dynamic>;
    final fxs = v['fixtures'] as Map<String, dynamic>;
    Map<String, Object?> input(Map<String, dynamic> fx) => {
          'skills': fx['skills'],
          'items': fx['items'],
          'states': fx['states'],
          'cards': {
            for (final e in (fx['cards'] as Map<String, dynamic>).entries) e.key: {...(e.value as Map), 'id': 0},
          },
          'today': fx['today'],
          'bac': {for (final e in (fx['bac_frequency'] as Map).entries) e.key: e.value['points']},
          'bac_day': fx['bac_day'],
          'seen': const {},
          'speed': 1.0,
        };
    final coefs = [for (final c in v['coefs'] as List) (c[0] as String, (c[1] as num).toDouble())];
    final want = (v['days'] as List).firstWhere((d) => d['name'] == 'after_m1_week') as Map<String, dynamic>;
    final out = dayPlanInIsolate({
      'mods': [for (final (m, c) in coefs) {'module': m, 'coef': c, 'ctx': input(fxs[m] as Map<String, dynamic>)}],
      'minutes': 20,
      'history': const [],
      'focus_s': {'m1': 3000, 'm2': 200},
    });
    final day = DayPlan.fromJson((out['day'] as Map).cast<String, dynamic>());
    expect(day.focus, want['out']['focus']);
    expect(jsonDecode(jsonEncode(day.toJson())), want['out']);
    expect(out['learn'], 'YC');
    expect((out['extras'] as List).length, 2);
    final sum = dayPlanSummary(day, null);
    expect([for (final b in sum.blocks) b.kind], ['review', 'learn', 'practice']);
    expect(sum.blocks.first.budgetS, 96);
    expect(sum.blocks.first.due, 6);
    final tp = TodayPlan(day: 1100, moduleId: 3014, plan: sum, dayPlan: day, extras: const [3013], computedAtMs: 1);
    final back = TodayPlan.fromJson(jsonDecode(jsonEncode(tp.toJson())))!;
    expect(jsonEncode(back.toJson()), jsonEncode(tp.toJson()));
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

  group('advisor 17 Dec evening', () {
    test('bac settings: the brain value wins, null falls back to app_config', () {
      final app = <String, dynamic>{
        'bac_date': '2027-06-13',
        'bac_date_confirmed': false,
        'bac_subjects': {
          'se': [
            {'key': 'svt', 'modules': [3011], 'coef': 6},
          ],
        },
      };
      // nothing set in brain_settings: app_config as before
      final none = BrainConfig.fromAnswer({'ok': true, 'enabled': true, 'mode': 'all'}, 'u1', DateTime(2026, 12, 17));
      expect(none.bacSubjects, isNull);
      expect(none.bacDate, isNull);
      expect(brainBacConfig(app, none), same(app));
      expect(brainBacDayOf(app, none), (day: brainDayOf(DateTime.parse('2027-06-13')), estimate: true));
      expect(brainBacDayOf(app), brainBacDayOf(app, none));
      // set there: the brain's own values
      final set = BrainConfig.fromAnswer({
        'ok': true,
        'enabled': true,
        'mode': 'all',
        'bac_date': '2027-06-06',
        'bac_date_confirmed': true,
        'bac_subjects': {
          'se': [
            {'key': 'math', 'modules': [3014], 'coef': 5},
          ],
        },
      }, 'u1', DateTime(2026, 12, 17));
      expect(brainBacDayOf(app, set), (day: brainDayOf(DateTime.parse('2027-06-06')), estimate: false));
      final merged = brainBacConfig(app, set);
      expect(streamModules(merged['bac_subjects'] as Map<String, dynamic>, 'se').single.module, 3014);
      expect(app['bac_date'], '2027-06-13'); // app_config itself is never changed
      // cached on the phone; an old cached copy without the keys still loads
      final back = BrainConfig.fromJson(jsonDecode(jsonEncode(set.toJson())))!;
      expect((back.bacDate, back.bacDateConfirmed), (set.bacDate, true));
      expect(jsonEncode(back.bacSubjects), jsonEncode(set.bacSubjects));
      final old = BrainConfig.fromJson({'enabled': true, 'mode': 'all', 'uid': 'u1', 'at': '2026-12-16T10:00:00Z'})!;
      expect((old.enabled, old.bacDate, old.bacSubjects, old.bacDateConfirmed), (true, null, null, null));
      // a brain date without confirmation is an estimate
      final est = BrainConfig.fromAnswer({'ok': true, 'enabled': true, 'bac_date': '2027-06-06'}, 'u1', DateTime(2026));
      expect(brainBacDayOf(app, est).estimate, isTrue);
    });

    test('day modules: official first, every other stream module with default weight 1', () {
      final subjects = <String, dynamic>{
        'se': [
          {'key': 'svt', 'modules': [3011], 'coef': 6},
          {'key': 'phys', 'modules': [3012, 3013], 'coef': 5},
        ],
      };
      final got = dayModules(subjects, 'se', [3014, 3012, 3011, 3006]);
      expect([for (final m in got) (m.module, m.subject, m.coef)], [
        (3011, 'svt', 6.0),
        (3012, 'phys', 2.5),
        (3013, 'phys', 2.5),
        (3014, 'm3014', 1.0),
        (3006, 'm3006', 1.0),
      ]);
      // no official data (TM): every module, weight 1, never 0
      expect([for (final m in dayModules(subjects, 'tm', [3020, 3021])) m.coef], [1.0, 1.0]);
    });

    test('plan history keeps "new" = new cards learned that day (safety valve)', () {
      final st = BrainPlanState.empty();
      st.recordSession(10, 300, quit: false, short: false, newCards: 2);
      st.recordSession(10, 120, quit: false, short: false, newCards: 1);
      expect(st.history.single.newCards, 3);
      expect(st.history.single.toJson()['new'], 3);
      for (final d in [11, 12, 13]) {
        st.recordSession(d, 300, quit: false, short: false);
      }
      expect([for (final h in st.history) h.newCards], [3, 0, 0, 0]);
      expect(valveOpen(st.history), isTrue);
      // an old entry without "new" never opens the valve
      final old = BrainPlanState({
        'history': [
          {'day': 1, 'done_s': 300},
          {'day': 2, 'done_s': 300, 'new': 0},
          {'day': 3, 'done_s': 300, 'new': 0},
        ],
      });
      expect(valveOpen(old.history), isFalse);
    });

    test('focus credit of a 2-focus day: one plan entry per focus module', () {
      final st = BrainPlanState.empty();
      st.logPlanFocus(5, {3014: 900, 3011: 900});
      st.logPlanFocus(5, {3014: 900, 3012: 900}); // rebuilt today: replaces both
      expect(st.focusCredit(6), {'3014': 900.0, '3012': 900.0});
    });

    testWidgets('bac mode: a calm bac line with no number, still hideable', (t) async {
      var hidden = false;
      await t.pumpWidget(host(BrainPlanCardView(
        state: cardState(bac: const BacLine(weeks: 0, estimate: true, bacMode: true)),
        moduleName: 'Chemistry',
        onStart: () {},
        onMinutes: (_) {},
        onHideBac: () => hidden = true,
      )));
      final line = t.widget<Text>(find.byKey(const ValueKey('brain-bac-line'))).data!;
      expect(line, 'Bac time: reviews and calm practice.');
      expect(RegExp(r'[0-9\u0660-\u0669]').hasMatch(line), isFalse);
      await t.tap(find.byKey(const ValueKey('brain-bac-hide')));
      expect(hidden, isTrue);
      expect(bacLine(100, 110, hide: true), isNull);
      expect(bacLine(100, 110)!.toJson(), {'key': 'bac_mode', 'estimate': true});
    });
  });

  group('polish 5: no endless spinner', () {
    testWidgets('brain session: a failing read shows Try again', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: host(BrainSessionPage(
        moduleId: 3013,
        runOverride: () async => throw StateError('db'),
      )),
      ));
      // the plan read is real (in-memory) database work
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ErrorView), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
    });

    testWidgets('placement: a failing read shows Try again', (t) async {
      await t.pumpWidget(host(const PlacementPage()));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ErrorView), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 30));
    });
  });
}
