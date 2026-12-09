// Founder screenshots of the «Challenge a friend» SETUP screen (founder 9 Dec redesign), Arabic and French,
// 360x800, text 1.0 and 1.3. The chapters are real bac chapter titles (public content); the question counts
// are SAMPLE numbers for the picture (fake repository, no database).
//
//   flutter test test_screens/challenge_setup_test.dart --update-goldens \
//     --dart-define=SHOT_OUT=C:/kampuslink/docs/claude/screens_challenge --dart-define=SHOT_PREFIX=after_
//
// Never committed pictures: docs/claude/screens_challenge/ is outside git.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject;
import 'package:shared_preferences/shared_preferences.dart';

import 'shot_env.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ]);
  await _font('NotoSans', [
    'assets/fonts/NotoSans-Regular.ttf',
    'assets/fonts/NotoSans-Bold.ttf',
  ]);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
}

ChallengeChapter _ch(
  FSubject s,
  int n,
  String ar,
  String fr,
  int firstLesson,
) => ChallengeChapter(
  subject: s,
  number: n,
  title: {'ar': ar, 'fr': fr},
  lessonIds: [firstLesson],
);

/// Real bac chapter titles (SE stream), French added for the picture.
final shotChapters = [
  _ch(
    FSubject.maths,
    1,
    'الدوال العددية: الاشتقاقية والاستمرارية',
    'Fonctions numériques : dérivabilité et continuité',
    1,
  ),
  _ch(
    FSubject.maths,
    2,
    'الدالتان الأسية واللوغاريتمية',
    'Fonctions exponentielle et logarithme',
    2,
  ),
  _ch(FSubject.maths, 5, 'المتتاليات العددية', 'Suites numériques', 3),
  _ch(
    FSubject.physics,
    1,
    'دراسة تحولات نووية',
    'Transformations nucléaires',
    10,
  ),
  _ch(
    FSubject.physics,
    2,
    'دراسة ظواهر كهربائية',
    'Phénomènes électriques',
    11,
  ),
  _ch(
    FSubject.physics,
    3,
    'تطور جملة ميكانيكية',
    "Évolution d'un système mécanique",
    12,
  ),
  _ch(FSubject.physics, 4, 'التطورات المهتزة', 'Évolutions oscillantes', 13),
  _ch(FSubject.physics, 5, 'مفهوم الموجة', "Le concept d'onde", 14),
  _ch(FSubject.svt, 1, 'تركيب البروتين', 'Synthèse des protéines', 20),
  _ch(
    FSubject.svt,
    4,
    'دور البروتينات في الدفاع عن الذات (المناعة)',
    'Rôle des protéines dans la défense du soi (immunité)',
    21,
  ),
  _ch(
    FSubject.svt,
    6,
    'تحويل الطاقة الضوئية إلى طاقة كيميائية كامنة (التركيب الضوئي)',
    "Conversion de l'énergie lumineuse en énergie chimique (photosynthèse)",
    22,
  ),
];

/// A repository with fixed chapters and SAMPLE question counts (no database reads).
class ShotChallengeRepository extends ChallengeRepository {
  ShotChallengeRepository({
    required super.db,
    required super.quiz,
    required super.prefs,
    this.perChapter = 12,
  }) : super(
         send: (m, u, h, [b]) async => http.Response('{}', 500),
         token: () => 'tok',
       );
  final int perChapter;

  @override
  Future<List<ChallengeChapter>> chapters(List<int> moduleIds) async =>
      shotChapters;

  @override
  Future<List<PickedQuestion>> questionsOf(
    ChallengeChapter c,
    String lang,
  ) async => [
    for (var i = 0; i < perChapter; i++)
      PickedQuestion(
        moduleId: 3000,
        lessonId: c.lessonIds.first,
        question: QuizQuestion(
          id: c.lessonIds.first * 100 + i,
          kind: 'mcq',
          prompt: 'Q$i',
          options: const ['a', 'b'],
          correctIndex: 0,
          explanation: '',
          language: lang,
        ),
      ),
  ];
}

/// All five lengths shown (as with the switch p2_challenge_40 on).
final shotOverrides = <Override>[challengeSizeOptionsProvider.overrideWithValue(challengeSizes)];

void main() {
  setUpAll(_loadFonts);
  final dir = shotDir('../docs/claude/screens_challenge');

  Future<void> run(
    WidgetTester t,
    String lang,
    double scale, {
    String? subject,
    int? chapter,
  }) async {
    t.view.physicalSize = const Size(360 * 2, 800 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    // ignore: invalid_use_of_visible_for_testing_member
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
            ShotChallengeRepository(
              db: db,
              quiz: QuizRepository(db, outbox, ProgressRepository(db, outbox)),
              prefs: p,
            ),
          ),
          ...shotOverrides,
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shotAppTheme(),
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ChallengeCreatePage(subject: subject, chapter: chapter),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$dir/${shotName(name)}.png'),
  );

  for (final lang in ['ar', 'fr']) {
    for (final scale in [1.0, 1.3]) {
      final tag = scale == 1.0 ? lang : '${lang}_text13';
      testWidgets('setup from a lesson $tag', (t) async {
        await run(t, lang, scale, subject: 'physics', chapter: 2);
        await shot('1_from_lesson_$tag');
      });
      testWidgets('setup from Home $tag', (t) async {
        await run(t, lang, scale);
        await shot('2_from_home_$tag');
      });
    }
  }
}
