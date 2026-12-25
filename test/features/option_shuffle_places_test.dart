// +22: the answer options are shown shuffled EVERYWHERE, and what is saved
// or sent is always the index of the source.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/brain/placement.dart';
import 'package:kampuslink/brain/elo.dart' show SkillRating;
import 'package:kampuslink/brain/plan_core.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/brain/brain_plan_service.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:kampuslink/data/learning/option_order.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reels/reel.dart';
import 'package:kampuslink/features/brain/brain_session_page.dart';
import 'package:kampuslink/features/brain/placement_page.dart';
import 'package:kampuslink/features/daily5/question_page.dart';
import 'package:kampuslink/features/reels/reel_cards.dart';
import 'package:kampuslink/features/video/video_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _n = 12;
const _words = ['the right one', 'wrong two', 'wrong three', 'wrong four'];

Map<String, dynamic> _bundle() => {
  'schema_version': 2,
  'module': {'id': 3013, 'name': 'Chimie', 'semester': 3},
  'version': 1,
  'languages': ['en'],
  'lessons': [
    {
      'id': 21,
      'position': 1,
      'source_lang': 'en',
      'i18n': {
        'en': {'title': 'T', 'blocks': <Object?>[]},
      },
      'cards': <Object?>[],
      'questions': [
        for (var i = 1; i <= _n; i++)
          {
            'id': 3000 + i,
            'kind': 'mcq',
            'correct_index': 0,
            'position': i,
            'i18n': {
              'en': {'prompt': 'Question $i', 'options': _words, 'explanation': 'why'},
            },
          },
      ],
    },
  ],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

Future<AppDatabase> _pump(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(320, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase(NativeDatabase.memory());
  await t.runAsync(() => BundleImporter(db).importBundle(_bundle()));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      isSignedInProvider.overrideWithValue(true),
      optionSeedProvider.overrideWithValue('student-1'),
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
    ],
    child: MaterialApp(
      theme: AppTheme.dark,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    ),
  ));
  await _settle(t);
  return db;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _close(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 30));
  await t.runAsync(db.close);
}

/// The original indexes from top to bottom.
List<int> _shown(WidgetTester t, String prefix, [int n = 4]) {
  final y = {for (var i = 0; i < n; i++) i: t.getTopLeft(find.byKey(ValueKey('$prefix$i'))).dy};
  return y.keys.toList()..sort((a, b) => y[a]!.compareTo(y[b]!));
}

void _spread(List<int> slots, {double most = 0.6}) {
  for (var s = 0; s < 4; s++) {
    expect(slots.where((x) => x == s).length, lessThanOrEqualTo((slots.length * most).ceil()), reason: '$slots');
  }
  expect(slots.toSet().length, greaterThan(2), reason: '$slots');
}

Future<List<Map<String, dynamic>>> _answers(WidgetTester t, AppDatabase db) async => [
  for (final r in (await t.runAsync(() => db.select(db.outbox).get()))!)
    if (r.kind == 'answer') (jsonDecode(r.payloadJson) as Map).cast<String, dynamic>(),
];

QuizQuestion _q(int id, {List<String> options = _words, int correct = 0}) => QuizQuestion(
  id: id, kind: 'mcq', correctIndex: correct, prompt: 'p', options: options, explanation: '', language: 'en');

void main() {
  group('the shared rule', () {
    test('true/false pairs and label options keep their order', () {
      for (final o in [
        ['صح', 'خطأ'], ['Vrai', 'Faux'], ['True', 'False'],
        ['A', 'B', 'C', 'D'], ['أ', 'ب', 'ج', 'د'], [r'$A$', '(B)', 'C.'], ['I', 'II', 'III'],
      ]) {
        for (var id = 0; id < 30; id++) {
          expect(optionOrder(id, 'u', o.length, options: o), [for (var i = 0; i < o.length; i++) i], reason: '$o');
        }
      }
    });
    test('real answers do not', () {
      for (final o in [_words, ['2', '3', '5', '7'], ['A and B', 'A', 'B', 'C'], ['increases', 'decreases']]) {
        expect(keepsNaturalOrder(o), isFalse, reason: '$o');
      }
      final firsts = [for (var id = 0; id < 400; id++) optionOrder(id, 'u', 4, options: _words).indexOf(0)];
      for (var s = 0; s < 4; s++) {
        expect(firsts.where((x) => x == s).length, inInclusiveRange(60, 140));
      }
    });
    test('games: a pair stays, words move, the right answer follows', () {
      final slots = <int>[];
      for (var i = 0; i < 200; i++) {
        final g = itemsFor([PlayQuestion(id: 'q:$i', kind: 'mcq', level: 1, prompt: 'p', options: _words, correct: 0)], LevelMode.classic, i).single;
        expect(g.options[g.correct], _words[0]);
        slots.add(g.correct);
      }
      _spread(slots, most: 0.35);
    });
  });

  test('challenge, the creator: shuffled on screen, ids only to the Worker, source index back', () {
    final slots = <int>[];
    for (var i = 0; i < 200; i++) {
      final p = PickedQuestion(moduleId: 1, lessonId: 2, question: _q(i), seed: 'student-1');
      final g = p.game;
      expect(g.options[g.correct], _words[0]);
      expect([for (final o in g.optionOrder!) _words[o]], g.options);
      expect(p.game.optionOrder, g.optionOrder); // stable
      expect(p.ids.keys, ['module_id', 'lesson_id', 'question_id']);
      slots.add(g.correct);
    }
    _spread(slots, most: 0.35);
  });

  test('challenge, the friend: the Worker\'s one board as it is; labels back in order', () {
    Challenge c(List<String> o, List<int> order, int correct) => Challenge({
      'questions': [
        {'question_id': 5, 'lesson_id': 2, 'correct': correct, 'option_order': order, 'ar': {'prompt': 'س', 'options': o, 'solution': ''}},
      ],
    });
    final g = c(['w3', 'w1', 'w2'], [2, 0, 1], 0).questions('ar').single;
    expect((g.options, g.correct, g.optionOrder), (['w3', 'w1', 'w2'], 0, [2, 0, 1]));
    final l = c(['C', 'A', 'B'], [2, 0, 1], 0).questions('ar').single;
    expect((l.options, l.correct, l.optionOrder), (['A', 'B', 'C'], 2, [0, 1, 2]));
  });

  testWidgets('video question: shuffled, stable, original index sent', (t) async {
    final db = await _pump(t, VideoPracticePage(moduleId: 3013, idsOverride: [for (var i = 1; i <= _n; i++) 3000 + i]));
    final slots = <int>[];
    for (var i = 0; i < _n; i++) {
      final before = _shown(t, 'option-');
      slots.add(before.indexOf(0));
      await t.tap(find.byKey(const ValueKey('option-2')));
      await _settle(t);
      expect(_shown(t, 'option-'), before); // nothing moves after the answer
      await t.tap(find.byKey(const ValueKey('video-practice-next')));
      await _settle(t);
    }
    _spread(slots);
    final sent = await _answers(t, db);
    expect(sent.length, _n);
    expect(sent.map((a) => a['choice']).toSet(), {2});
    await _close(t, db);
  });

  testWidgets('Brain session: shuffled, original index sent', (t) async {
    final items = [for (var i = 1; i <= _n; i++) PlanItem(id: 'q:${3000 + i}', kind: 'q', skill: 's1', difficulty: 2)];
    final db = await _pump(
      t,
      BrainSessionPage(
        moduleId: 3013,
        extra: true,
        runOverride: () async => BrainRun(
          data: BrainModuleData(moduleId: 3013, skills: const [], items: items, lessonOf: const {}, refOf: const {}, chapterOf: const {}),
          ctx: PlanCtx(
            skills: const [PlanSkill(id: 's1', order: 1)],
            items: items,
            states: {'s1': SkillRating(theta: 0, n: 5, lastDay: 90)},
            cards: const {},
            today: 100,
          ),
          ladder: const BrainLadder(),
          misconceptions: const {},
          state: BrainPlanState.empty(),
          levelsBefore: const {},
        ),
      ),
    );
    final slots = <int>[];
    var asked = 0;
    while (find.byKey(const ValueKey('option-0')).evaluate().isNotEmpty && asked < _n) {
      asked++;
      slots.add(_shown(t, 'option-').indexOf(0));
      await t.ensureVisible(find.byKey(const ValueKey('option-0')));
      await t.tap(find.byKey(const ValueKey('option-0')));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('brain-next')));
      await _settle(t);
    }
    expect(asked, greaterThan(3));
    expect(slots.toSet().length, greaterThan(1), reason: '$slots');
    final sent = await _answers(t, db);
    expect(sent.length, asked);
    expect(sent.map((a) => a['choice']).toSet(), {0});
    await _close(t, db);
  });

  testWidgets('placement: shuffled, graded on the original index', (t) async {
    final db = await _pump(
      t,
      PlacementPage(subjectsOverride: [
        PlacementSubject('chem', 5, const [3013], [
          for (var i = 0; i < 12; i++)
            PlacementQuestion(id: 'chem:$i', cluster: 'c${i % 3}', difficulty: 1 + i % 3, data: {
              'prompt': {'en': 'Question $i'},
              'options': [for (final w in _words) {'en': w}],
              'correct_index': 0,
            }),
        ]),
      ]),
    );
    await t.tap(find.byKey(const ValueKey('placement-start')));
    await _settle(t);
    final slots = <int>[];
    while (find.byKey(const ValueKey('option-0')).evaluate().isNotEmpty && slots.length < 12) {
      slots.add(_shown(t, 'option-').indexOf(0));
      await t.tap(find.text(_words[0]));
      await _settle(t);
      expect(find.byIcon(Icons.close), findsNothing);
      await t.tap(find.byKey(const ValueKey('placement-next')));
      await _settle(t);
    }
    expect(slots.length, greaterThan(5));
    _spread(slots, most: 0.7);
    await _close(t, db);
  });

  testWidgets('one question page: shuffled, original index saved', (t) async {
    final slots = <int>[];
    for (var i = 1; i <= 8; i++) {
      final db = await _pump(t, QuestionPage(questionId: 3000 + i));
      final y = [for (final w in _words) t.getTopLeft(find.text(w)).dy];
      slots.add(([...y]..sort()).indexOf(y[0]));
      if (i == 1) {
        await t.tap(find.text(_words[3]));
        await _settle(t);
        expect((await _answers(t, db)).single['choice'], 3);
      }
      await _close(t, db);
    }
    expect(slots.toSet().length, greaterThan(2), reason: '$slots');
  });

  testWidgets('reels question: shuffled, original index saved and restored', (t) async {
    final slots = <int>[];
    for (var i = 1; i <= _n; i++) {
      int? got;
      final reel = QuestionReel(questionId: i, moduleId: 3013, prompt: 'p', options: _words, correct: 0, language: 'en');
      Widget card(int? saved) => MaterialApp(
        theme: AppTheme.dark,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: QuestionReelCard(key: UniqueKey(), reel: reel, accent: Colors.teal, seed: 's', saved: saved, onAnswer: (c) => got = c),
        ),
      );
      await t.pumpWidget(card(null));
      await t.pump();
      final before = _shown(t, 'reel-opt-');
      slots.add(before.indexOf(0));
      await t.tap(find.text(_words[1]));
      await t.pump(const Duration(seconds: 1));
      expect(got, 1);
      await t.pumpWidget(card(1));
      await t.pump();
      expect(_shown(t, 'reel-opt-'), before); // reopened: same places
    }
    _spread(slots);
    await t.pumpWidget(const SizedBox());
  });
}
