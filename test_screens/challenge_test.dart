// Founder screenshots of the REAL challenge screens (job 6), Arabic and French, 360x780. Worker faked; the
// questions are the starter fixture's (public CDN content); names and scores are SAMPLE values for the picture.
//
//   flutter test test_screens/challenge_test.dart --update-goldens
//
// Writes docs/claude/screens/job6_<step>_<lang>.png.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/features/challenge/challenge_landing.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', ['assets/fonts/Cairo-Regular.ttf', 'assets/fonts/Cairo-SemiBold.ttf', 'assets/fonts/Cairo-Bold.ttf']);
  await _font('NotoSans', ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf']);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic']),
    ('KaTeX_Math', ['Italic']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [for (final f in files) '$k/$fam-$f.ttf']);
  }
}

void main() {
  setUpAll(_loadFonts);
  final starter = jsonDecode(File('test_screens/fixtures/starter_se.json').readAsStringSync()) as Map;
  final qs = [
    for (final q in (starter['questions'] as List).cast<Map>())
      {
        'question_id': 1, 'lesson_id': 2, 'correct': q['correct'], 'option_order': q['option_order'],
        'ar': {'prompt': q['ar']['prompt'], 'options': q['ar']['options'], 'solution': q['ar']['solution']},
      },
  ];
  Map<String, Object> challenge({required bool played}) => {
    'code': 'ABCD23', 'title': 'beat_me', 'subject': 'physics', 'size': 5, 'expired': false,
    'creator': {'name': 'swift_comet42', 'score': 4},
    'results': [
      {'name': 'swift_comet42', 'score': 4, 'me': false},
      if (played) {'name': 'calm_prism07', 'score': 5, 'me': true},
    ],
    'questions': qs,
  };

  for (final lang in ['ar', 'fr']) {
    Future<void> run(WidgetTester t, Widget page, Map<String, Object> body) async {
      t.view.physicalSize = const Size(360 * 2, 780 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // test_screens/ is not test/: the analyzer does not see a test here
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(p),
            challengeRepositoryProvider.overrideWithValue(
              ChallengeRepository(
                db: db,
                quiz: QuizRepository(db, OutboxRepository(db), ProgressRepository(db, OutboxRepository(db))),
                prefs: p,
                token: () => 'tok',
                send: (m, u, h, [b]) async => http.Response.bytes(utf8.encode(jsonEncode(body)), 200),
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page,
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(WidgetTester t, String step) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/claude/screens/job6_${step}_$lang.png'),
    );

    testWidgets('job6 share card $lang', (t) async {
      await run(
        t,
        FhemtFrame(
          child: Scaffold(body: ChallengeShareView(challenge: Challenge(challenge(played: false)), score: 4)),
        ),
        const {},
      );
      await shot(t, '1-share-card');
    });

    testWidgets('job6 friend opens $lang', (t) async {
      await run(t, const ChallengePlayPage(code: 'ABCD23'), challenge(played: false));
      await shot(t, '2-friend-before');
    });

    testWidgets('job6 result $lang', (t) async {
      await run(t, const ChallengePlayPage(code: 'ABCD23'), challenge(played: true));
      await shot(t, '3-result');
    });

    testWidgets('job6 web landing $lang', (t) async {
      final preview = {...challenge(played: false)}..remove('questions');
      await run(t, ChallengeLandingPage(code: 'ABCD23', load: () async => preview), const {});
      await shot(t, '4-web-landing');
    });
  }
}
