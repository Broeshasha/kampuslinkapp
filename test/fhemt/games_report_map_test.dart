// Founder 5 Dec: «Report a mistake» on every played question / card, the
// world map margins + pinned world title, Arabic titles keep RTL.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/game_session.dart';
import 'package:kampuslink/data/games/play_question.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/cases/report_sheet.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/math_text.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/games/episode_widgets.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;

Widget _wrap(Widget child, {String lang = 'en'}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: FhemtLook(forceReduceMotion: true, child: Scaffold(body: child)),
);

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

List<PlayQuestion> _pool(int n) => [
  for (var i = 0; i < n; i++)
    PlayQuestion(
      id: 'q:${100 + i}',
      kind: const ['recall', 'concept', 'short_calc'][i % 3],
      level: 1 + i % 3,
      prompt: 'Question $i?',
      options: ['right $i', 'wrong a$i', 'wrong b$i'],
      correct: 0,
      lessonId: 7,
    ),
];

World _world(int n, {String title = 'Chapter'}) =>
    buildWorld(chapterRef: 'chapter_0$n', number: n, title: title, questions: _pool(40), seed: 1);

Future<void> _openMenu(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('report-mistake-menu')));
  await t.pumpAndSettle();
  await t.tap(find.text('Report a mistake'));
  await t.pumpAndSettle();
}

void main() {
  group('report a mistake entry', () {
    testWidgets('game level question', (t) async {
      final items = itemsFor(_pool(5), LevelMode.classic, 1);
      final session = GameSession(
        mode: LevelMode.classic,
        items: items,
        timers: List.filled(items.length, 0),
        target: items.length,
        bot: planBot(level: 20, levels: List.filled(items.length, 2), timers: List.filled(items.length, 20), seed: 1),
      );
      GameItem? reported;
      await t.pumpWidget(_wrap(LevelGameView(
        session: session,
        accent: Colors.blue,
        onFinished: (_) {},
        onReport: (i) => reported = i,
      )));
      await _openMenu(t);
      expect(reported?.source.id, items.first.source.id);
    });

    testWidgets('Daily 5 / first match question', (t) async {
      for (final mode in GameMode.values) {
        GameQuestion? reported;
        await t.pumpWidget(_wrap(QuizGameView(
          key: ValueKey(mode),
          mode: mode,
          questions: const [
            GameQuestion(question: 'Q?', options: ['a', 'b'], correct: 0, poolId: 'c:55'),
          ],
          botAnswers: const [true],
          onReport: (q) => reported = q,
        )));
        await _openMenu(t);
        expect(reported?.poolId, 'c:55', reason: '$mode');
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('daily5FromJson keeps the pool id', (t) async {
      final qs = daily5FromJson({
        'questions': [
          {
            'id': 's:689:s2',
            'correct': 0,
            'ar': {'prompt': 'س؟', 'options': ['أ', 'ب']},
          },
        ],
      }, 'ar');
      expect(qs.single.poolId, 's:689:s2');
    });

    testWidgets('episode flash card', (t) async {
      int? reported;
      await t.pumpWidget(_wrap(EpisodeCardsView(
        cards: const [(front: 'F1', back: 'B1'), (front: 'F2', back: 'B2')],
        accent: Colors.green,
        onDone: () {},
        onReport: (i) => reported = i,
      )));
      await _openMenu(t);
      expect(reported, 0);
    });

    testWidgets('no entry when nothing is reportable', (t) async {
      await t.pumpWidget(_wrap(EpisodeCardsView(
        cards: const [(front: 'F1', back: 'B1')],
        accent: Colors.green,
        onDone: () {},
      )));
      expect(find.byKey(const ValueKey('report-mistake-menu')), findsNothing);
    });

    testWidgets('a played slide is queued in the outbox on its set (offline)', (t) async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await t.pumpWidget(ProviderScope(
        overrides: [
          outboxRepositoryProvider.overrideWithValue(OutboxRepository(db)),
          outboxSyncProvider.overrideWithValue(null),
        ],
        child: _wrap(Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => reportPlayedItem(context, ref, poolId: 's:689:s2', lessonId: 7),
            child: const Text('go'),
          ),
        )),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('Report a mistake'), findsOneWidget);
      await t.tap(find.byType(FilledButton));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      final rows = await t.runAsync(() => db.select(db.outbox).get());
      final ops = [
        for (final r in rows!)
          if (r.kind == 'content_report') jsonDecode(r.payloadJson) as Map,
      ];
      expect(ops.single['target_type'], 'set');
      expect(ops.single['target_id'], '689');
      expect(ops.single['lesson_id'], 7);
      expect(ops.single['note'], 'slide s2');
    });
  });

  group('world map (screenshot review 360x800)', () {
    for (final lang in ['ar', 'fr']) {
      testWidgets('Play pill keeps the page margin ($lang)', (t) async {
        _phone(t);
        // level 1..10 current in turn: the pill moves side to side
        for (var reached = 0; reached < 9; reached++) {
          await t.pumpWidget(_wrap(
            WorldMapView(
              subject: FSubject.arabic,
              worlds: [
                MapWorld(
                  world: _world(1),
                  unlocked: true,
                  records: {for (var n = 1; n <= reached; n++) n: const LevelRecord(stars: 1)},
                ),
              ],
              onPlay: (_, _) {},
            ),
            lang: lang,
          ));
          await t.pumpAndSettle();
          final r = t.getRect(find.byType(FilledButton));
          expect(r.left, greaterThanOrEqualTo(16), reason: 'level ${reached + 1}');
          expect(r.right, lessThanOrEqualTo(360 - 16), reason: 'level ${reached + 1}');
          await t.pumpWidget(const SizedBox());
        }
      });
    }

    for (final lite in [false, true]) {
      testWidgets('lazy: 10 worlds, opens at the current level of world 9 (lite $lite)', (t) async {
        _phone(t);
        final worlds = [
          for (var w = 1; w <= 10; w++)
            MapWorld(
              world: _world(w, title: w.isEven ? 'عنوان طويل جدا للفصل رقم $w في الأدب العربي الحديث' : 'Chapter $w'),
              unlocked: w <= 9,
              records: w < 9
                  ? {for (var n = 1; n <= 10; n++) n: const LevelRecord(stars: 3)}
                  : w == 9
                  ? {1: const LevelRecord(stars: 1), 2: const LevelRecord(stars: 1)}
                  : const {},
            ),
        ];
        var played = '';
        await t.pumpWidget(_wrap(
          FhemtDeviceLite(
            lite: lite,
            child: WorldMapView(subject: FSubject.arabic, worlds: worlds, onPlay: (w, n) => played = '$w:$n'),
          ),
          lang: 'fr',
        ));
        await t.pumpAndSettle();
        // the first worlds are not built at all
        expect(find.text('Monde 1'), findsNothing);
        expect(find.text('Monde 2'), findsNothing);
        final play = find.byType(FilledButton);
        expect(play, findsOneWidget);
        final r = t.getRect(play);
        expect(r.top, greaterThan(0));
        expect(r.bottom, lessThan(800));
        await t.tap(play);
        expect(played, '8:3');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('the current world title shows when the map opens', (t) async {
      _phone(t);
      await t.pumpWidget(_wrap(
        WorldMapView(
          subject: FSubject.arabic,
          worlds: [MapWorld(world: _world(1, title: 'البلاغة'), unlocked: true, records: const {})],
          onPlay: (_, _) {},
        ),
        lang: 'fr',
      ));
      await t.pumpAndSettle();
      final bar = find.byKey(const ValueKey('world-title-bar'));
      expect(bar, findsOneWidget);
      final title = find.descendant(of: bar, matching: find.byType(MathText));
      expect(t.widget<MathText>(title).textDirection, TextDirection.rtl);
      expect(t.getRect(bar).top, greaterThanOrEqualTo(0));
    });
  });

  testWidgets('Continue row: an Arabic world title keeps RTL in a French UI', (t) async {
    await t.pumpWidget(_wrap(
      ContinuePlayingCard(
        subject: FSubject.arabic,
        worldNumber: 2,
        worldTitle: 'النصوص الأدبية في العصر الحديث',
        level: 3,
        onTap: () {},
      ),
      lang: 'fr',
    ));
    final m = t.widget<MathText>(find.byType(MathText));
    expect(m.textDirection, TextDirection.rtl);
    expect(t.takeException(), isNull);
  });
}
