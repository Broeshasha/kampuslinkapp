// Challenge a friend: the setup (founder 9 Dec) - 1 subject or Mixed, 2 chapters (multi-select, All topics),
// 3 number of questions (5/10, 20/30/40 behind p2_challenge_40), the Play button always visible, calm capping,
// and what goes to the kl-challenge Worker.

import 'dart:convert';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;
import 'package:shared_preferences/shared_preferences.dart';

ChallengeChapter _ch(FSubject s, int n, String title) =>
    ChallengeChapter(subject: s, number: n, title: {'ar': title, 'fr': title}, lessonIds: [s.index * 100 + n]);

/// Fixed chapters; questions per chapter from [counts] (default 12). Prompt = 'subject-chapter-i'.
class _FakeRepo extends ChallengeRepository {
  _FakeRepo({
    required super.db,
    required super.quiz,
    required super.prefs,
    required this.list,
    this.counts = const {},
    super.send = _noNet,
  }) : super(token: () => 'tok');
  final List<ChallengeChapter> list;
  final Map<String, int> counts;

  static Future<http.Response> _noNet(String m, Uri u, Map<String, String> h, [String? b]) async =>
      http.Response('{}', 500);

  @override
  Future<List<ChallengeChapter>> chapters(List<int> moduleIds) async => list;

  @override
  Future<List<PickedQuestion>> questionsOf(ChallengeChapter c, String lang) async => [
    for (var i = 0; i < (counts['${c.subject.name}-${c.number}'] ?? 12); i++)
      PickedQuestion(
        moduleId: 3002,
        lessonId: c.lessonIds.first,
        question: QuizQuestion(
          id: c.lessonIds.first * 1000 + i, kind: 'mcq', correctIndex: 0,
          prompt: '${c.subject.name}-${c.number}-$i', options: const ['a', 'b'], explanation: '', language: lang,
        ),
      ),
  ];
}

final _chapters = [
  _ch(FSubject.maths, 1, 'Limits'),
  _ch(FSubject.maths, 2, 'Logarithm'),
  _ch(FSubject.physics, 1, 'Nuclear'),
  _ch(FSubject.physics, 2, 'Electrical phenomena'),
  _ch(FSubject.physics, 3, 'Mechanics'),
  _ch(FSubject.svt, 1, 'Proteins'),
];

Future<void> _pump(
  WidgetTester t, {
  String lang = 'en',
  double scale = 1,
  Size size = const Size(360, 800),
  List<ChallengeChapter>? list,
  Map<String, int> counts = const {},
  bool big = false,
  String? subject,
  int? chapter,
}) async {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final outbox = OutboxRepository(db);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(p),
        challengeRepositoryProvider.overrideWithValue(
          _FakeRepo(
            db: db,
            quiz: QuizRepository(db, outbox, ProgressRepository(db, outbox)),
            prefs: p,
            list: list ?? _chapters,
            counts: counts,
          ),
        ),
        challengeSizeOptionsProvider.overrideWithValue(big ? challengeSizes : const [5, 10]),
      ],
      child: MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: ChallengeCreatePage(subject: subject, chapter: chapter),
      ),
    ),
  );
  await t.pumpAndSettle();
}

bool _selected(WidgetTester t, String key) =>
    t.widget<Semantics>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Semantics)).first)
        .properties.selected == true;

List<GameQuestion> _played(WidgetTester t) => t.widget<QuizGameView>(find.byType(QuizGameView)).questions;

void main() {
  group('rules', () {
    test('length: asked, capped to the phone, then to what the Worker accepts', () {
      // today (Worker: exactly 5 or 10)
      expect(challengeEffectiveSize(10, 40, big: false), 10);
      expect(challengeEffectiveSize(10, 7, big: false), 5);
      expect(challengeEffectiveSize(5, 4, big: false), 0);
      expect(challengeEffectiveSize(40, 100, big: false), 10);
      // after the Worker change (5..40)
      expect(challengeEffectiveSize(40, 100, big: true), 40);
      expect(challengeEffectiveSize(20, 17, big: true), 17);
      expect(challengeEffectiveSize(30, 3, big: true), 0);
      expect(challengeSizes, [5, 10, 20, 30, 40]);
    });

    test('Mixed: questions taken evenly from each subject', () {
      final groups = [
        List.generate(30, (i) => 'm$i'),
        List.generate(30, (i) => 'p$i'),
        List.generate(2, (i) => 's$i'),
      ];
      final out = spreadPick(groups, 10, Random(1));
      expect(out, hasLength(10));
      expect(out.toSet(), hasLength(10));
      expect(out.where((x) => x.startsWith('m')).length, 4);
      expect(out.where((x) => x.startsWith('p')).length, 4);
      expect(out.where((x) => x.startsWith('s')).length, 2); // a small subject gives what it has
      expect(spreadPick(groups, 100, Random(1)), hasLength(62)); // never more than there is
    });

    test('subjects the Worker does not know are sent as general; fixed titles', () {
      expect(workerSubject(FSubject.physics), 'physics');
      expect(workerSubject(FSubject.arabic), 'general');
      expect(workerSubject(FSubject.general), 'general');
      expect(challengeTitleFor(mixed: true, topics: 0, size: 10), 'bac_warmup');
      expect(challengeTitleFor(mixed: false, topics: 1, size: 10), 'chapter_check');
      expect(challengeTitleFor(mixed: false, topics: 0, size: 5), 'quick_five');
      expect(challengeTitleFor(mixed: false, topics: 2, size: 10), 'beat_me');
      for (final t in ['bac_warmup', 'chapter_check', 'quick_five', 'beat_me']) {
        expect(challengeTitles, contains(t)); // = the Worker's TITLES
      }
    });

    test('what the Worker gets: ids only, subject, chapter only when one chapter', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final outbox = OutboxRepository(db);
      final sent = <Map<String, dynamic>>[];
      final repo = _FakeRepo(
        db: db,
        quiz: QuizRepository(db, outbox, ProgressRepository(db, outbox)),
        prefs: p,
        list: _chapters,
        send: (m, u, h, [b]) async {
          sent.add(jsonDecode(b!) as Map<String, dynamic>);
          return http.Response.bytes(utf8.encode(jsonEncode({'challenge': {'code': 'ABCD23'}})), 200);
        },
      );
      final picked = (await repo.questionsOf(_chapters[3], 'en')).take(5).toList();
      await repo.create(title: 'beat_me', subject: FSubject.general, picked: picked, score: 3, seconds: 40);
      await repo.create(title: 'chapter_check', subject: FSubject.physics, chapter: 2, picked: picked, score: 3,
          seconds: 40);
      expect(sent[0].containsKey('chapter'), isFalse); // Mixed / several chapters: no chapter
      expect(sent[0]['subject'], 'general');
      expect(sent[0]['items'], hasLength(5));
      expect((sent[0]['items'] as List).first, {'module_id': 3002, 'lesson_id': 102, 'question_id': 102000});
      expect(sent[1]['chapter'], 2);
      expect(sent[1]['subject'], 'physics');
      expect(sent[1].keys.toSet(), {'title', 'subject', 'chapter', 'items', 'score', 'seconds'}); // no free text
    });
  });

  group('screen', () {
    testWidgets('from Home: Mixed, 10 questions; Play = an even mix of my subjects', (t) async {
      await _pump(t);
      expect(_selected(t, 'subject-mixed'), isTrue);
      expect(_selected(t, 'size-10'), isTrue);
      expect(find.text('Questions from all your subjects'), findsOneWidget);
      expect(find.byKey(const ValueKey('topic-all')), findsNothing);
      expect(find.byKey(const ValueKey('size-20')), findsNothing); // Worker: 5 or 10 today
      await t.tap(find.byKey(const ValueKey('challenge-play')));
      await t.pumpAndSettle();
      final qs = _played(t);
      expect(qs, hasLength(10));
      for (final s in ['maths', 'physics', 'svt']) {
        expect(qs.where((q) => q.question.startsWith(s)).length, inInclusiveRange(3, 4));
      }
    });

    testWidgets('subject -> All topics; then some topics; back to All', (t) async {
      await _pump(t);
      await t.tap(find.byKey(const ValueKey('subject-physics')));
      await t.pumpAndSettle();
      expect(_selected(t, 'topic-all'), isTrue);
      expect(find.byKey(const ValueKey('topic-1')), findsOneWidget);
      expect(find.text('2. Electrical phenomena'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('topic-2')));
      await t.tap(find.byKey(const ValueKey('topic-3')));
      await t.pumpAndSettle();
      expect(_selected(t, 'topic-all'), isFalse);
      expect(_selected(t, 'topic-2'), isTrue);
      expect(_selected(t, 'topic-3'), isTrue);
      await t.tap(find.byKey(const ValueKey('size-5')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('challenge-play')));
      await t.pumpAndSettle();
      final qs = _played(t);
      expect(qs, hasLength(5));
      expect(qs.every((q) => q.question.startsWith('physics-2-') || q.question.startsWith('physics-3-')), isTrue);
    });

    testWidgets('choosing every chapter = All topics; the All chip clears the choice', (t) async {
      await _pump(t, subject: 'maths');
      await t.tap(find.byKey(const ValueKey('topic-1')));
      await t.pumpAndSettle();
      expect(_selected(t, 'topic-all'), isFalse);
      await t.tap(find.byKey(const ValueKey('topic-2')));
      await t.pumpAndSettle();
      expect(_selected(t, 'topic-all'), isTrue);
      await t.tap(find.byKey(const ValueKey('topic-1')));
      await t.tap(find.byKey(const ValueKey('topic-all')));
      await t.pumpAndSettle();
      expect(_selected(t, 'topic-1'), isFalse);
      expect(_selected(t, 'topic-all'), isTrue);
    });

    testWidgets('from a lesson: its subject and chapter are chosen', (t) async {
      await _pump(t, subject: 'physics', chapter: 2);
      expect(_selected(t, 'subject-physics'), isTrue);
      expect(_selected(t, 'topic-2'), isTrue);
      expect(_selected(t, 'topic-all'), isFalse);
    });

    testWidgets('a rematch of a Mixed challenge (subject general): Mixed', (t) async {
      await _pump(t, subject: 'general');
      expect(_selected(t, 'subject-mixed'), isTrue);
    });

    testWidgets('fewer questions than asked: calm words, a shorter challenge, never a failure', (t) async {
      await _pump(t, subject: 'physics', chapter: 1, counts: {'physics-1': 7});
      expect(find.text('7 questions available · The challenge will have 5 questions'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('challenge-play')));
      await t.pumpAndSettle();
      expect(_played(t), hasLength(5));
    });

    testWidgets('20 / 30 / 40 once the Worker takes them; capped to exactly what there is', (t) async {
      await _pump(t, big: true, subject: 'physics', chapter: 1, counts: {'physics-1': 17});
      for (final n in challengeSizes) {
        expect(find.byKey(ValueKey('size-$n')), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('size-20')));
      await t.pumpAndSettle();
      expect(find.text('17 questions available'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('challenge-play')));
      await t.pumpAndSettle();
      expect(_played(t), hasLength(17));
    });

    testWidgets('not enough for any challenge: words, Play off', (t) async {
      await _pump(t, subject: 'physics', chapter: 1, counts: {'physics-1': 3});
      expect(find.byKey(const ValueKey('challenge-note')), findsOneWidget);
      final b = t.widget<FilledButton>(find.byKey(const ValueKey('challenge-play')));
      expect(b.onPressed, isNull);
    });

    testWidgets('Play always visible: small screen, text 1.3, long chapter list, Arabic', (t) async {
      final long = [
        for (var i = 1; i <= 12; i++)
          _ch(FSubject.svt, i, 'تحويل الطاقة الضوئية إلى طاقة كيميائية كامنة (التركيب الضوئي) $i'),
      ];
      await _pump(t, lang: 'ar', scale: 1.3, size: const Size(320, 560), list: long, subject: 'svt');
      expect(t.takeException(), isNull);
      final play = t.getRect(find.byKey(const ValueKey('challenge-play')));
      expect(play.bottom, lessThanOrEqualTo(560));
      expect(play.height, greaterThanOrEqualTo(48));
      // the list scrolls under the button; the button stays put
      await t.drag(find.byKey(const ValueKey('challenge-steps')), const Offset(0, -2000));
      await t.pumpAndSettle();
      expect(t.getRect(find.byKey(const ValueKey('challenge-play'))), play);
      for (final e in find.byKey(const ValueKey('topic-12')).evaluate()) {
        expect(e.size!.height, greaterThanOrEqualTo(48));
      }
      await t.tap(find.byKey(const ValueKey('challenge-play')));
      await t.pumpAndSettle();
      expect(_played(t), hasLength(10));
    });

    testWidgets('RTL: Mixed is the first chip on the right; chips >= 48 dp', (t) async {
      await _pump(t, lang: 'ar');
      final mixed = t.getRect(find.byKey(const ValueKey('subject-mixed')));
      final maths = t.getRect(find.byKey(const ValueKey('subject-maths')));
      expect(mixed.center.dx, greaterThan(maths.center.dx));
      expect(mixed.height, greaterThanOrEqualTo(48));
      expect(find.text('منوّع'), findsOneWidget);
      expect(find.text('أسئلة من كل موادك'), findsOneWidget);
    });

    testWidgets('French texts', (t) async {
      await _pump(t, lang: 'fr', subject: 'physics');
      expect(find.text('Matière'), findsOneWidget);
      expect(find.text('Tous les chapitres'), findsOneWidget);
      expect(find.text('Nombre de questions'), findsOneWidget);
    });
  });
}
