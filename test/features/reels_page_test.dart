import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart'
    show visibleModulesProvider;
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reels/reel_answers.dart';
import 'package:kampuslink/data/reels/reels_source.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/reels/reel_cards.dart'
    show QuestionReelCard, reelLanguageFor;
import 'package:kampuslink/features/reels/reels_checkpoint.dart';
import 'package:kampuslink/features/reels/reels_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _card = FlashReel(
  cardId: 11,
  moduleId: 3001,
  lessonId: 5,
  front: 'Front of the card',
  back: 'Back of the card',
  language: 'en',
);

const _question = QuestionReel(
  questionId: 22,
  moduleId: 3001,
  lessonId: 5,
  prompt: 'Which one is right?',
  options: ['Wrong one', 'Right one'],
  correct: 1,
  explanation: 'Because it is.',
  language: 'en',
);

class _Fixed implements ReelFeedSource {
  _Fixed(this.items);
  final List<Reel> items;
  @override
  Future<List<Reel>> load(String lang) async => items;
}

Future<AppDatabase> _pump(
  WidgetTester tester, {
  List<Reel> items = const [_card, _question],
  bool online = true,
  Size size = const Size(360, 800),
  double textScale = 1,
  String lang = 'en',
  Future<void> Function(AppDatabase db)? seed,
  int start = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase(NativeDatabase.memory());
  if (seed != null) await tester.runAsync(() => seed(db));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(), // a fresh app each time (new overrides)
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
        visibleModulesProvider.overrideWithValue(const AsyncData([])),
        reelFeedSourceProvider.overrideWithValue(_Fixed(items)),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MaterialApp(
          theme: AppTheme.dark,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: ReelsPage(start: start),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

Future<List<(String, Map<String, dynamic>)>> _ops(AppDatabase db) async => [
  for (final r in await db.select(db.outbox).get())
    (r.kind, (jsonDecode(r.payloadJson) as Map).cast<String, dynamic>()),
];

Future<void> _next(WidgetTester tester) async {
  await tester.fling(
    find.byKey(const ValueKey('reels-pager')),
    const Offset(0, -500),
    1500,
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

void main() {
  test('feed rules: 2 cards then 1 question; finite (no hard stop at 30)', () {
    final cards = [
      for (var i = 0; i < 200; i++)
        FlashReel(cardId: i, moduleId: 1, front: 'f', back: 'b'),
    ];
    final qs = [
      for (var i = 0; i < 5; i++)
        QuestionReel(
          questionId: i,
          moduleId: 1,
          prompt: 'p',
          options: const ['a', 'b'],
          correct: 0,
        ),
    ];
    final mixed = mixReels(cards, qs);
    expect(mixed.length, reelsMaxItems);
    // Nav V2: more than 30 (a pause every 30), still an honest end
    expect(reelsMaxItems, greaterThan(reelsCheckpointEvery));
    expect(reelsMaxItems, lessThanOrEqualTo(120));
    expect(mixed[2], isA<QuestionReel>());
    expect(mixed[0], isA<FlashReel>());
    expect(mixReels(const [], qs).length, 5); // questions alone still play
  });

  test('VideoReel is a real variant, dropped until the player exists', () {
    const v = VideoReel(
      videoId: 'x',
      moduleId: 1,
      title: 't',
      manifestUrl: 'https://files.kampus-link.com/v1/x.m3u8',
    );
    expect(v.id, 'v:x');
    expect(reelsVideosEnabled, isFalse);
    final c = ProviderContainer(
      overrides: [
        reelFeedSourceProvider.overrideWithValue(_Fixed([v, _card])),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(reelsProvider('en').future), completion([_card]));
  });

  testWidgets('never empty: nothing on the phone -> the calm Study card', (
    tester,
  ) async {
    final db = await _pump(tester, items: const []);
    expect(find.byType(ReelsEmpty), findsOneWidget);
    expect(find.text('Go to Study'), findsOneWidget);
    await _close(tester, db);
  });

  testWidgets('flash card: tap flips; «I knew it» is saved and reviewed', (
    tester,
  ) async {
    final db = await _pump(tester);
    expect(find.text('Front of the card'), findsOneWidget);
    expect(find.text('Tap to see the answer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reel-flip')));
    await tester.pumpAndSettle();
    expect(find.text('Back of the card'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reel-knew')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reel-saved')), findsOneWidget);
    final c = ProviderScope.containerOf(tester.element(find.byType(ReelsPage)));
    expect(await c.read(reelAnswersProvider).saved(), {'c:11': 1});
    final ops = await _ops(db);
    expect(ops.single.$1, 'review');
    expect(ops.single.$2['card_id'], 11);
    expect(ops.single.$2['correct'], true);
    await _close(tester, db);
  });

  testWidgets('C10: the WHOLE card flips: centre, the hint line, the edge', (
    tester,
  ) async {
    final db = await _pump(tester);
    final card = find.byKey(const ValueKey('reel-flip'));
    final box = tester.getRect(card);
    // the card is big: far more than 48 x 48 dp
    expect(box.width, greaterThanOrEqualTo(48));
    expect(box.height, greaterThanOrEqualTo(48));

    // 1. the hint «Tap to see the answer» itself (was dead before)
    await tester.tap(find.text('Tap to see the answer'));
    await tester.pumpAndSettle();
    expect(find.text('Back of the card'), findsOneWidget);

    // 2. back face: tap the centre (text) -> front again
    await tester.tapAt(box.center);
    await tester.pumpAndSettle();
    expect(find.text('Front of the card'), findsOneWidget);

    // 3. the very edge of the card (12 dp inside its corner)
    await tester.tapAt(box.topLeft + const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(find.text('Back of the card'), findsOneWidget);

    // the answer buttons still answer (they are not a flip)
    final knew = find.byKey(const ValueKey('reel-knew'));
    expect(tester.getSize(knew).height, greaterThanOrEqualTo(48));
    await tester.tap(knew);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reel-saved')), findsOneWidget);
    expect(find.text('Back of the card'), findsOneWidget);
    await _close(tester, db);
  });

  testWidgets('question: the answer is saved and sent as a normal answer op', (
    tester,
  ) async {
    final db = await _pump(tester);
    await _next(tester);
    expect(find.text('Which one is right?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reel-opt-1')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
    expect(find.text('Because it is.'), findsOneWidget);
    final c = ProviderScope.containerOf(tester.element(find.byType(ReelsPage)));
    expect(await c.read(reelAnswersProvider).saved(), {'q:22': 1});
    final ops = await _ops(db);
    expect(ops.single.$1, 'answer');
    expect(ops.single.$2['question_id'], 22);
    expect(ops.single.$2['choice'], 1);
    // a second tap does nothing (one answer per reel)
    await tester.tap(find.byKey(const ValueKey('reel-opt-0')));
    await tester.pumpAndSettle();
    expect((await _ops(db)).length, 1);
    await _close(tester, db);
  });

  testWidgets('saved answers come back (the card opens answered)', (
    tester,
  ) async {
    final db = await _pump(
      tester,
      items: const [_question],
      seed: (db) {
        final outbox = OutboxRepository(db);
        return ReelAnswers(
          db,
          outbox,
          ProgressRepository(db, outbox),
        ).answerQuestion(_question, 0);
      },
    );
    expect(find.byKey(const ValueKey('reel-saved')), findsOneWidget);
    expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reel-opt-1')));
    await tester.pumpAndSettle();
    expect((await _ops(db)).length, 1); // nothing sent twice
    await _close(tester, db);
  });

  testWidgets('report a mistake is on every card', (tester) async {
    final db = await _pump(tester);
    expect(find.byKey(const ValueKey('reel-report')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reel-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report a mistake').last);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await _next(tester);
    expect(find.byKey(const ValueKey('reel-report')), findsOneWidget);
    await _close(tester, db);
  });

  testWidgets('offline: the feed still plays (phone copy) with the note', (
    tester,
  ) async {
    final db = await _pump(tester, online: false);
    expect(find.text('Offline · saved items'), findsOneWidget);
    expect(find.text('Front of the card'), findsOneWidget);
    await _close(tester, db);
  });

  testWidgets('honest end after the last card; nothing cut at 320 x1.3', (
    tester,
  ) async {
    for (final lang in ['ar', 'fr']) {
      final db = await _pump(
        tester,
        size: const Size(320, 640),
        textScale: 1.3,
        lang: lang,
      );
      await tester.tap(find.byKey(const ValueKey('reel-flip')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _next(tester);
      await tester.tap(find.byKey(const ValueKey('reel-opt-0')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // a long answered card scrolls inside: «Next» moves on
      final next = find.byKey(const ValueKey('reel-next'));
      await tester.scrollUntilVisible(
        next,
        100,
        scrollable: find
            .descendant(
              of: find.byType(QuestionReelCard),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reels-end')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester, db);
    }
  });

  // ---- Nav V2: a gentle checkpoint every 30 cards (no hard stop) ----

  /// [n] reels: every 3rd a question, the rest flash cards (made-up text).
  List<Reel> many(int n) => [
    for (var i = 0; i < n; i++)
      i % 3 == 2
          ? QuestionReel(
              questionId: 1000 + i,
              moduleId: 3001,
              prompt: 'Question $i?',
              options: const ['Wrong', 'Right'],
              correct: 1,
              language: 'en',
            )
          : FlashReel(
              cardId: 2000 + i,
              moduleId: 3001,
              front: 'Front $i',
              back: 'Back $i',
              language: 'en',
            ),
  ];

  test('checkpoint rule: every 30, never at 0 or on the end card', () {
    expect(isReelsCheckpoint(0, 90), isFalse);
    expect(isReelsCheckpoint(29, 90), isFalse);
    expect(isReelsCheckpoint(30, 90), isTrue);
    expect(isReelsCheckpoint(60, 90), isTrue);
    expect(isReelsCheckpoint(45, 90), isFalse);
    expect(isReelsCheckpoint(30, 30), isFalse); // the honest end instead
    // the quiz: 3 items of the cards just seen, questions first
    final q = checkpointQuiz(many(30));
    expect(q.length, reelsCheckpointQuestions);
    expect(q.every((r) => r is QuestionReel), isTrue);
    expect(checkpointQuiz(many(2)).length, 2); // what there is
    expect(checkpointQuiz(const []), isEmpty);
  });

  testWidgets('checkpoint at 30 and 60; «Keep going» continues the cards', (
    tester,
  ) async {
    final db = await _pump(tester, items: many(70), start: 29);
    expect(find.byKey(const ValueKey('reels-checkpoint')), findsNothing);
    await _next(tester); // card 31 (index 30)
    expect(find.byKey(const ValueKey('reels-checkpoint')), findsOneWidget);
    expect(find.text('30 done! Quick 3-question quiz?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('checkpoint-keep-going')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reels-checkpoint')), findsNothing);
    expect(find.text('31/70'), findsOneWidget);
    // back and forth over 30: not again
    await tester.fling(
      find.byKey(const ValueKey('reels-pager')),
      const Offset(0, 500),
      1500,
    );
    await tester.pumpAndSettle();
    await _next(tester);
    expect(find.byKey(const ValueKey('reels-checkpoint')), findsNothing);
    // on to 60: the pause comes back once
    for (var i = 30; i < 59; i++) {
      await _next(tester);
      expect(find.byKey(const ValueKey('reels-checkpoint')), findsNothing);
    }
    expect(find.text('60/70'), findsOneWidget);
    await _next(tester);
    expect(find.text('60 done! Quick 3-question quiz?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('checkpoint-keep-going')));
    await tester.pumpAndSettle();
    expect(find.text('61/70'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester, db);
  });

  testWidgets('checkpoint quiz: 3 questions of the cards just seen, saved', (
    tester,
  ) async {
    final db = await _pump(tester, items: many(40), start: 29);
    await _next(tester);
    await tester.tap(find.byKey(const ValueKey('checkpoint-quiz')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reels-checkpoint-quiz')), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    // asked fresh, from the 30 just seen (questions 2, 5, 8...)
    expect(find.text('Question 2?'), findsOneWidget);
    for (var k = 0; k < 3; k++) {
      final opt = find.descendant(
        of: find.byKey(const ValueKey('reels-checkpoint-quiz')),
        matching: find.byKey(const ValueKey('reel-opt-1')),
      );
      await tester.tap(opt);
      await tester.pumpAndSettle();
      if (k < 2) {
        await tester.tap(find.byKey(const ValueKey('checkpoint-next')));
        await tester.pumpAndSettle();
        expect(find.text('${k + 2}/3'), findsOneWidget);
      }
    }
    // the answers are kept like any other answer
    final ops = await _ops(db);
    expect(ops.where((o) => o.$1 == 'answer').length, 3);
    await tester.tap(find.byKey(const ValueKey('checkpoint-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reels-checkpoint-quiz')), findsNothing);
    expect(find.text('31/40'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester, db);
  });

  test('Arabic text is laid out right to left in any app language', () {
    expect(reelLanguageFor('مرحبا بك', 'fr'), 'ar');
    expect(reelLanguageFor('Bonjour', 'ar'), 'fr');
    expect(reelLanguageFor('Hello', 'en'), 'en');
  });
}
