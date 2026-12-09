// Founder screenshots of the REAL app pages for build 16 (not the design
// gallery), Arabic, French and English, 360x800 dp, text size 1.0; the main
// screens again at text size 1.3 (<name>_<lang>_x13.png). The whole app (router, shell,
// 4-tab bar) is pumped with a guest student on the bac SE track; the server,
// the CDN and the Home Worker are faked (never the real network). Content:
// the reviewed SVT chapter 2 items (fixtures/games_svt_ch2.json) and a
// small English module (shape of v1/m/3007). Night Battle time, streak and
// Home slides are SAMPLE values (nothing here is shown to students).
//
//   flutter test test_screens/v16_screens_test.dart --update-goldens
//
// Writes docs/claude/screens_v16/NN_<name>_<lang>[_x13].png.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:flutter_test/flutter_test.dart' as flutter_test show testWidgets;
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/founder.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart' show isBacProvider;
import 'package:kampuslink/data/core_loop/daily5_progress.dart'
    show bacStreamProvider;
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/home/spot_acted.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/games/games_pages.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'games_fixtures.dart';
import 'nb_fixtures.dart' show nbScreens;

// ------------------------------------------------------------------ fonts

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
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  const k = 'packages/flutter_math_fork/lib/katex_fonts/fonts';
  for (final (fam, files) in [
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic', 'BoldItalic']),
    ('KaTeX_Math', ['Italic', 'BoldItalic']),
    ('KaTeX_AMS', ['Regular']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
    ('KaTeX_Size3', ['Regular']),
    ('KaTeX_Size4', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [
      for (final f in files) '$k/$fam-$f.ttf',
    ]);
  }
  // NOTE: a few theme styles name no font family (FilledButton / chip
  // labels, lib/core/theme/app_theme.dart): the test font draws them as
  // boxes here; the phone draws them with its system font, not Cairo.
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

// ---------------------------------------------------------------- content

const svt = 3001, physics = 3002, philosophy = 3006, english = 3007;
const svtLessons = [501, 502, 503];

final _svtFixture =
    jsonDecode(File('test_screens/fixtures/games_svt_ch2.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> get _svtChapter =>
    (_svtFixture['chapter'] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> get _svtQuestions =>
    (_svtFixture['questions'] as List).cast<Map<String, dynamic>>();

Map<String, dynamic> _unit(int n, String ref, Map title) => {
  'number': n,
  'ref': ref,
  'title': title,
};

/// SVT (3001): the reviewed chapter 2 items as 3 lessons of chapter 2.
Map<String, dynamic> _svtBundle() {
  final qs = _svtQuestions;
  final cards = (_svtFixture['cards'] as List).cast<Map<String, dynamic>>();
  final title = _svtChapter['title'] as Map;
  return {
    'module': {'id': svt, 'name': 'علوم الطبيعة والحياة', 'academic_year': '3AS'},
    'version': 1,
    'languages': ['ar', 'en'],
    'lessons': [
      for (var l = 0; l < svtLessons.length; l++)
        {
          'id': svtLessons[l],
          'position': 100 + l,
          'source_lang': 'ar',
          'unit': _unit(2, 'chapter_02', title),
          'i18n': {
            'ar': {
              'title': '${title['ar']} (${l + 1})',
              'blocks': [
                {'id': 'b1', 'type': 'paragraph', 'content': '${title['ar']}'},
                for (final c in cards.skip(l).take(2))
                  {'id': 'b${c.hashCode}', 'type': 'paragraph', 'content': '${c['ar']['back']}'},
              ],
            },
            'en': {
              'title': '${title['en']} (${l + 1})',
              'blocks': [
                {'id': 'b1', 'type': 'paragraph', 'content': '${title['en']}'},
                for (final c in cards.skip(l).take(2))
                  {'id': 'b${c.hashCode}', 'type': 'paragraph', 'content': '${c['en']['back']}'},
              ],
            },
          },
          'cards': [
            if (l == 0)
              for (var c = 0; c < cards.length; c++)
                {
                  'id': 9000 + c,
                  'position': c,
                  'i18n': {
                    'ar': {'front': cards[c]['ar']['front'], 'back': cards[c]['ar']['back']},
                    'en': {'front': cards[c]['en']['front'], 'back': cards[c]['en']['back']},
                  },
                },
          ],
          'questions': [
            for (var i = l; i < qs.length; i += svtLessons.length)
              {
                'id': 8000 + i,
                'kind': 'mcq',
                'correct_index': qs[i]['correct'],
                'position': i,
                'i18n': {
                  for (final lang in ['ar', 'en'])
                    lang: {
                      'prompt': qs[i][lang]['prompt'],
                      'options': qs[i][lang]['options'],
                      'explanation': qs[i][lang]['solution'],
                    },
                },
              },
          ],
        },
    ],
    'sets': <Object?>[],
    'resources': <Object?>[],
    'glossary': <Object?>[],
  };
}

List<Map<String, Object?>> _svtPool() => [
  for (var i = 0; i < _svtQuestions.length; i++)
    {
      'id': 'q:${8000 + i}',
      'src': 'quiz',
      'kind': _svtQuestions[i]['kind'],
      'level': _svtQuestions[i]['level'],
      'question_id': 8000 + i,
      'chapter_ref': 'chapter_02',
      'bac': _svtQuestions[i]['bac'],
      'duel_ok': true,
      'timer': _svtQuestions[i]['timer'],
      'points': _svtQuestions[i]['points'],
    },
];

/// English as the CDN ships it (shape of v1/m/3007; see games_play_tab_test).
Map<String, dynamic> _englishBundle() => {
  'module': {'id': english, 'name': 'اللغة الإنجليزية', 'academic_year': '3AS'},
  'version': 7027,
  'languages': ['ar', 'en'],
  'lessons': [
    for (final l in [1, 2])
      {
        'id': 650 + l,
        'position': 100 + l,
        'source_lang': 'ar',
        'unit': _unit(1, 'chapter_01', {'ar': 'ورقة الإنجليزية', 'en': 'The English paper'}),
        'i18n': {
          'ar': {'title': 'درس $l', 'blocks': <Object?>[]},
          'en': {'title': 'Lesson $l', 'blocks': <Object?>[]},
        },
        'cards': <Object?>[],
        'questions': [
          for (var q = 0; q < 8; q++)
            {
              'id': 7000 + l * 100 + q,
              'kind': 'mcq',
              'correct_index': 2,
              'position': q,
              'i18n': {
                'ar': {'prompt': 'Question $l.$q?', 'options': ['was', 'were', 'had been $q', 'is'], 'explanation': '-'},
                'en': {'prompt': 'Question $l.$q?', 'options': ['was', 'were', 'had been $q', 'is'], 'explanation': '-'},
              },
            },
        ],
      },
  ],
  'sets': <Object?>[],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

List<Map<String, Object?>> _englishPool() => [
  for (final l in [1, 2])
    for (var q = 0; q < 8; q++)
      {
        'id': 'q:${7000 + l * 100 + q}',
        'src': 'quiz',
        'kind': q.isEven ? 'concept' : 'short_calc',
        'level': 1 + q % 3,
        'question_id': 7000 + l * 100 + q,
        'chapter_ref': 'chapter_01',
        'duel_ok': true,
        'timer': 20,
      },
];

/// A module with lessons only (no game pool on the CDN).
Map<String, dynamic> _plainBundle(int id, String name, int lessonId, String ar, String en) => {
  'module': {'id': id, 'name': name, 'academic_year': '3AS'},
  'version': 1,
  'languages': ['ar', 'en'],
  'lessons': [
    {
      'id': lessonId,
      'position': 100,
      'source_lang': 'ar',
      'unit': _unit(1, 'chapter_01', {'ar': ar, 'en': en}),
      'i18n': {
        'ar': {'title': ar, 'blocks': <Object?>[]},
        'en': {'title': en, 'blocks': <Object?>[]},
      },
      'cards': <Object?>[],
      'questions': <Object?>[],
    },
  ],
  'sets': <Object?>[],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

Future<AppDatabase> _db() async {
  final db = AppDatabase(NativeDatabase.memory());
  final imp = BundleImporter(db);
  await imp.importBundle(_svtBundle());
  await imp.importBundle(_plainBundle(physics, 'العلوم الفيزيائية', 601, 'تطور جملة ميكانيكية', 'Evolution of a mechanical system'));
  await imp.importBundle(_plainBundle(philosophy, 'الفلسفة', 611, 'الإدراك والإحساس', 'Perception and sensation'));
  await imp.importBundle(_englishBundle());
  // the guest studied: SVT lesson 1 done, lesson 2 opened
  await db.into(db.lessonProgress).insert(
    LessonProgressCompanion.insert(
      lessonId: const Value(501),
      completed: const Value(true),
      score: const Value(4),
      completedAt: Value(DateTime.utc(2026, 12, 3)),
    ),
  );
  await db.into(db.readingPositions).insert(
    ReadingPositionsCompanion.insert(
      lessonId: const Value(502),
      blockId: 'b1',
      progress: 0.4,
      updatedAt: DateTime.utc(2026, 12, 4),
    ),
  );
  return db;
}

/// The CDN: SVT and English have duel pools, Philosophy none, Physics
/// never answers (the 5 s "taking longer" state).
DuelPoolStore _cdn(AppDatabase db, Completer<Uint8List> hang) {
  Map<String, Uint8List> files = {};
  String manifestFor(int id, List<Map<String, Object?>>? pool, String ch) {
    final path = 'v1/m/$id/manifest.json';
    if (pool == null) {
      files[path] = Uint8List.fromList(utf8.encode(jsonEncode({'duels': []})));
      return path;
    }
    final blob = Uint8List.fromList(utf8.encode(jsonEncode({'entries': pool})));
    final sha = sha256.convert(blob).toString();
    files['v1/b/$sha.json'] = blob;
    files[path] = Uint8List.fromList(
      utf8.encode(jsonEncode({
        'duels': [
          {'chapter_ref': ch, 'path': 'v1/b/$sha.json', 'sha256': sha},
        ],
      })),
    );
    return path;
  }

  final paths = {
    svt: manifestFor(svt, _svtPool(), 'chapter_02'),
    english: manifestFor(english, _englishPool(), 'chapter_01'),
    philosophy: manifestFor(philosophy, null, ''),
    physics: 'v1/m/$physics/manifest.json',
  };
  return DuelPoolStore(
    db: db,
    manifestPath: (id) => paths[id],
    get: (url) async {
      if (url.path.contains('/m/$physics/')) return hang.future;
      final f = files.entries.where((e) => url.path.endsWith(e.key)).firstOrNull;
      if (f == null) throw Exception('404 ${url.path}');
      return f.value;
    },
  );
}

// -------------------------------------------------------------- the fakes

class _Auth implements AuthGateway {
  _Auth(this.current);
  @override
  AuthView current;
  final _c = StreamController<AuthView>.broadcast();
  @override
  Stream<AuthView> get changes => _c.stream;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> signOutLocal() async {}
}

/// SAMPLE streak: 6 days, 3/5 answers today.
class _Streak extends StreakController {
  @override
  Future<StreakInfo?> build() async => StreakInfo.fromJson({
    'rule': 'qualify',
    'current': 6,
    'today': {'answers': 3, 'need_answers': 5, 'done': false},
    'freezes': 2,
    'next_milestone': 7,
    'week': [
      for (final s in ['done', 'freeze', 'today', 'future', 'future', 'future', 'future'])
        {'state': s},
    ],
  });

  @override
  Future<void> refresh() async {}
}

/// Home Worker answer (sample): the bac countdown banner only; the game
/// slides are added by the app.
final _homeJson = jsonEncode({
  'v': 1,
  'new_student': false,
  'spotlight': <Object?>[],
  'shelves': <Object?>[],
});

String _worldTitle(String lang) => '${(_svtChapter['title'] as Map)[lang == 'fr' ? 'ar' : lang]}';

/// Tonight's Night Battle: in 3 hours (sample).
NbGame _nbGame(DateTime now) => NbGame(
  id: 'nb-sample-se',
  streams: const ['se'],
  subject: 'physics',
  startsAt: now.toUtc().add(const Duration(hours: 3)),
  n: 15,
);

const _flags = Phase2Flags(
  newLook: true,
  homeV2: true,
  streakV2: true,
  onboarding: true,
  nightBattle: true,
  exactReminders: true,
  worldMap: true,
  episodeCards: true,
  gameModes: true,
  smartTimers: true,
  botPersonality: true,
);

const _out = '../docs/claude/screens_v16';

Future<void> _settle(WidgetTester t, {int n = 15}) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Text size of the current pass (1.0, or 1.3 for the _x13 shots).
double _scale = 1;

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(720, 1600);
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = _scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Screens shot again at text size 1.3 (founder 5 Dec).
const _x13 = {
  '03 home',
  '09-10 bot game',
  '11 result',
  '13 nb lobby',
  '14 profile',
  '15 reels',
  '18 me settings',
  '19 nb board',
};

GoRouter _router(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Router<Object>).first)).read(routerProvider);

void main() {
  setUpAll(_loadFonts);

  for (final (x13, lang) in [
    for (final x in [false, true])
      for (final l in ['ar', 'fr', 'en']) (x, l),
  ]) {
    final sfx = x13 ? '_x13' : '';
    Future<void> shot(WidgetTester t, String name) => expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('$_out/${name}_$lang$sfx.png'),
    );

    /// One screen; in the 1.3 pass only the [_x13] screens.
    void testWidgets(String name, Future<void> Function(WidgetTester) body) {
      if (x13 && !_x13.contains(name.substring(0, name.lastIndexOf(' ')))) {
        return;
      }
      flutter_test.testWidgets('$name${x13 ? ' x1.3' : ''}', (t) async {
        _scale = x13 ? 1.3 : 1.0;
        await body(t);
      });
    }

    Future<void> close(WidgetTester t, {AppDatabase? db, Completer<Uint8List>? hang}) async {
      await t.pumpWidget(const SizedBox());
      hang?.complete(Uint8List(0));
      await t.pump(const Duration(seconds: 25));
      if (db != null) await t.runAsync(db.close);
    }

    /// The whole app; [guest] = signed in as a guest bac SE student.
    Future<(AppDatabase, Completer<Uint8List>)> app(
      WidgetTester t, {
      bool guest = true,
      String? start,
    }) async {
      _phone(t);
      final now = DateTime.now();
      final hang = Completer<Uint8List>();
      final db = (await t.runAsync(_db))!;
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'ui_language': lang,
        // the student acted on tonight's slide: the Night Battle Home card
        SpotActed.key: [
          'g_nb_nb-sample-se',
        ],
        // the guest's cached get_me (SAMPLE made-up username)
        'server_stats': jsonEncode({'username': 'swift_comet42', 'xp': 0, 'current_streak': 6}),
        'server_stats_at': DateTime.now().toIso8601String(),
        // levels 1-3 of SVT world 2 played (sample stars)
        'games_v1:levels:$svt': jsonEncode({
          for (var n = 1; n <= 3; n++)
            'chapter_02:$n': LevelRecord(stars: n == 3 ? 1 : 3 - n % 2, best: 8, plays: 1).toJson(),
        }),
        // last level played (Home «Continue» row)
        'games_v1:last': jsonEncode(
          LastPlayed(
            moduleId: svt,
            chapterRef: 'chapter_02',
            level: 4,
            worldNumber: 2,
            worldTitle: _worldTitle(lang),
            subject: 'svt',
          ).toJson(),
        ),
      });
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            onboardingStatusProvider.overrideWithValue(
              guest ? OnboardingStatus.done : OnboardingStatus.needed,
            ),
            if (guest) ...[
              authGatewayProvider.overrideWithValue(
                _Auth(const AuthView.user('guest-sample', isGuest: true)),
              ),
              phase2FlagsProvider.overrideWithValue(_flags),
              isBacProvider.overrideWithValue(true),
              bacStreamProvider.overrideWithValue('se'),
            ],
            // release build look: no founder tools
            founderToolsProvider.overrideWithValue(false),
            appDatabaseProvider.overrideWithValue(db),
            duelPoolStoreProvider.overrideWithValue(_cdn(db, hang)),
            streakProvider.overrideWith(_Streak.new),
            homeTokenProvider.overrideWithValue(() => 'tok'),
            homeFetchProvider.overrideWithValue(
              (u, h) async => http.Response(_homeJson, 200),
            ),
            nbNowProvider.overrideWithValue(DateTime.now),
            nbTonightProvider.overrideWith(
              (ref) async => NbTonight(
                status: NbStatus.game,
                game: _nbGame(now),
                day: algiersDay(now),
              ),
            ),
          ],
          child: const KampusLinkApp(),
        ),
      );
      await _settle(t);
      if (start != null) {
        _router(t).go(start);
        await _settle(t);
      }
      return (db, hang);
    }

    Future<void> openPlay(WidgetTester t, int module) async {
      _router(t).go('/modules/$module');
      await _settle(t);
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await _settle(t, n: 20);
    }

    // 1 + 2: first screen and the sign-in screen behind its link
    testWidgets('01-02 onboarding $lang', (t) async {
      final (db, hang) = await app(t, guest: false);
      await shot(t, '01_onboarding_start');
      await t.tap(find.text(FhemtStrings(lang).haveAccountSignIn));
      await _settle(t);
      await shot(t, '02_signin');
      await close(t, db: db, hang: hang);
    });

    // 3 + 17a: Home with the tab bar
    testWidgets('03 home $lang', (t) async {
      final (db, hang) = await app(t);
      await shot(t, '03_home');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await _settle(t, n: 6);
      await shot(t, '03b_home_scrolled');
      await close(t, db: db, hang: hang);
    });

    testWidgets('04 study $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules');
      await shot(t, '04_study_modules');
      await close(t, db: db, hang: hang);
    });

    testWidgets('05-06 svt $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules/$svt');
      await shot(t, '05_subject_lessons');
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await _settle(t, n: 20);
      await shot(t, '06_subject_play_map');
      await close(t, db: db, hang: hang);
    });

    testWidgets('07 english play $lang', (t) async {
      final (db, hang) = await app(t);
      await openPlay(t, english);
      await shot(t, '07_english_play_map');
      await close(t, db: db, hang: hang);
    });

    testWidgets('08 no games $lang', (t) async {
      final (db, hang) = await app(t);
      await openPlay(t, philosophy);
      await shot(t, '08_no_games_soon');
      await close(t, db: db, hang: hang);
    });

    testWidgets('16 slow $lang', (t) async {
      final (db, hang) = await app(t);
      _router(t).go('/modules/$physics');
      await _settle(t);
      await t.tap(find.text(GamesStrings(lang).tabPlay));
      await _settle(t, n: 4);
      await t.pump(const Duration(seconds: 6));
      await t.pump(const Duration(milliseconds: 300));
      await shot(t, '16_slow_try_again');
      await close(t, db: db, hang: hang);
    });

    testWidgets('12 episode cards $lang', (t) async {
      final (db, hang) = await app(t);
      final nav = Navigator.of(t.element(find.byType(Scaffold).first), rootNavigator: true);
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const EpisodeCardsPage(moduleId: svt, lessonId: 501),
          ),
        ),
      );
      await _settle(t, n: 20);
      await shot(t, '12a_episode_card_front');
      await t.tap(find.text(GamesStrings(lang).tapToFlip));
      await t.pump(const Duration(milliseconds: 300));
      await _settle(t, n: 8);
      await shot(t, '12b_episode_card_back');
      await close(t, db: db, hang: hang);
    });

    testWidgets('13 nb lobby $lang', (t) async {
      final (db, hang) = await app(t);
      unawaited(_router(t).push('/nb'));
      await _settle(t);
      await shot(t, '13_nb_lobby');
      await close(t, db: db, hang: hang);
    });

    testWidgets('14 profile $lang', (t) async {
      // the guest card's Row overflows (lib/features/profile/guest_save.dart):
      // logged, not failed, so the pictures still get made
      final errors = <String>[];
      final before = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      addTearDown(() => FlutterError.onError = before);
      final (db, hang) = await app(t, start: '/profile');
      await shot(t, '14_profile_guest');
      await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await _settle(t, n: 6);
      await shot(t, '14b_profile_scrolled');
      FlutterError.onError = before;
      for (final e in errors.toSet()) {
        debugPrint('14 profile $lang: $e');
      }
      await close(t, db: db, hang: hang);
    });

    testWidgets('18 me settings $lang', (t) async {
      final (db, hang) = await app(t, start: '/profile/settings');
      await _settle(t, n: 6);
      await shot(t, '18_me_settings');
      await close(t, db: db, hang: hang);
    });

    testWidgets('15 reels $lang', (t) async {
      final (db, hang) = await app(t, start: '/reels');
      await _settle(t, n: 10);
      await shot(t, '15_reels');
      await close(t, db: db, hang: hang);
    });

    testWidgets('17 lesson no tab bar $lang', (t) async {
      final (db, hang) = await app(t, start: '/modules/$svt/lesson/502');
      await _settle(t, n: 10);
      await shot(t, '17_lesson_no_navbar');
      await close(t, db: db, hang: hang);
    });

    // 9-11: the level game (the real LevelGameView / LevelResultView, as
    // LevelPage builds them) with the reviewed SVT items.
    Widget game(Widget body) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: FhemtFrame(child: Scaffold(body: body)),
    );

    testWidgets('09-10 bot game $lang', (t) async {
      _phone(t);
      final g = GamesStrings(lang);
      final s = gamesSession(lang, LevelMode.classic);
      await t.pumpWidget(
        game(
          LevelGameView(
            session: s,
            accent: FhemtColors.light.chapter(FSubject.svt, 1),
            botName: g.botName(24),
            botLevel: 24,
            botLine: g.botHello(GameBot.tier(24), respectful: false),
            botTalks: true,
            onFinished: (_) {},
            onLeave: () {},
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text(g.botThinking), findsOneWidget);
      await shot(t, '09_bot_thinking');
      final delay = s.bot!.seconds[0];
      await t.pump(Duration(milliseconds: (delay * 1000).round() + 100));
      expect(find.text(g.botAnswered), findsOneWidget);
      final wrong = (s.items[0].correct + 1) % s.items[0].options.length;
      // Arabic options may carry LRI/PDI marks (chemical formulas): match without them
      final label = s.items[0].options[wrong];
      await t.tap(
        find.byWidgetPredicate((w) =>
            w is RichText &&
            w.text.toPlainText().replaceAll(RegExp('[\u2066-\u2069]'), '') == label).first,
      );
      await t.pump(const Duration(milliseconds: 400));
      await shot(t, '10_bot_answered_line');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('11 result $lang', (t) async {
      _phone(t);
      await t.pumpWidget(game(gamesResult(lang)));
      await t.pump(const Duration(milliseconds: 1500));
      await shot(t, '11_level_result');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    // 19: the Night Battle board in game (a question, then the ranks after
    // the reveal). SAMPLE session from nb_fixtures.dart (made-up names).
    testWidgets('19 nb board $lang', (t) async {
      _phone(t);
      for (final (key, name) in [
        ('nb_question', '19a_nb_board_question'),
        ('nb_ranks', '19b_nb_board_ranks'),
      ]) {
        final (build, page, wait) = nbScreens[key]!;
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page ? build(lang) : FhemtFrame(child: Scaffold(body: build(lang))),
          ),
        );
        for (var i = 0; i < wait; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await shot(t, name);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      }
    });
  }
}
