// The whole app (router, shell, tab bar) with a guest bac SE student and
// fake servers (CDN, Home Worker, Night Battle), shared by the founder
// screenshot tests (v16_screens_test.dart, responsive_shots_test.dart).
// Content: the reviewed SVT chapter 2 items (fixtures/games_svt_ch2.json)
// and small sample modules. SAMPLE values only; never the real network.
// Not a test file itself (no _test suffix).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/founder.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart' show isBacProvider;
import 'package:kampuslink/data/core_loop/daily5_progress.dart'
    show bacStreamProvider;
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/home/spot_acted.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ------------------------------------------------------------------ fonts

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> loadShotFonts() async {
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

final _svtFixture = jsonDecode(
  File('test_screens/fixtures/games_svt_ch2.json').readAsStringSync(),
) as Map<String, dynamic>;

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
    'module': {
      'id': svt,
      'name': 'علوم الطبيعة والحياة',
      'academic_year': '3AS',
    },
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
                  {
                    'id': 'b${c.hashCode}',
                    'type': 'paragraph',
                    'content': '${c['ar']['back']}',
                  },
              ],
            },
            'en': {
              'title': '${title['en']} (${l + 1})',
              'blocks': [
                {'id': 'b1', 'type': 'paragraph', 'content': '${title['en']}'},
                for (final c in cards.skip(l).take(2))
                  {
                    'id': 'b${c.hashCode}',
                    'type': 'paragraph',
                    'content': '${c['en']['back']}',
                  },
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
                    'ar': {
                      'front': cards[c]['ar']['front'],
                      'back': cards[c]['ar']['back'],
                    },
                    'en': {
                      'front': cards[c]['en']['front'],
                      'back': cards[c]['en']['back'],
                    },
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
        'unit': _unit(1, 'chapter_01', {
          'ar': 'ورقة الإنجليزية',
          'en': 'The English paper',
        }),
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
                'ar': {
                  'prompt': 'Question $l.$q?',
                  'options': ['was', 'were', 'had been $q', 'is'],
                  'explanation': '-',
                },
                'en': {
                  'prompt': 'Question $l.$q?',
                  'options': ['was', 'were', 'had been $q', 'is'],
                  'explanation': '-',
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
Map<String, dynamic> _plainBundle(
  int id,
  String name,
  int lessonId,
  String ar,
  String en,
) => {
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

Future<AppDatabase> harnessDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  final imp = BundleImporter(db);
  await imp.importBundle(_svtBundle());
  await imp.importBundle(
    _plainBundle(
      physics,
      'العلوم الفيزيائية',
      601,
      'تطور جملة ميكانيكية',
      'Evolution of a mechanical system',
    ),
  );
  await imp.importBundle(
    _plainBundle(
      philosophy,
      'الفلسفة',
      611,
      'الإدراك والإحساس',
      'Perception and sensation',
    ),
  );
  await imp.importBundle(_englishBundle());
  // the guest studied: SVT lesson 1 done, lesson 2 opened
  await db
      .into(db.lessonProgress)
      .insert(
        LessonProgressCompanion.insert(
          lessonId: const Value(501),
          completed: const Value(true),
          score: const Value(4),
          completedAt: Value(DateTime.utc(2026, 12, 3)),
        ),
      );
  await db
      .into(db.readingPositions)
      .insert(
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
DuelPoolStore harnessCdn(AppDatabase db, Completer<Uint8List> hang) {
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
      utf8.encode(
        jsonEncode({
          'duels': [
            {'chapter_ref': ch, 'path': 'v1/b/$sha.json', 'sha256': sha},
          ],
        }),
      ),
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
      final f = files.entries
          .where((e) => url.path.endsWith(e.key))
          .firstOrNull;
      if (f == null) throw Exception('404 ${url.path}');
      return f.value;
    },
  );
}

// -------------------------------------------------------------- the fakes

class HarnessAuth implements AuthGateway {
  HarnessAuth(this.current);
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
class HarnessStreak extends StreakController {
  @override
  Future<StreakInfo?> build() async => StreakInfo.fromJson({
    'rule': 'qualify',
    'current': 6,
    'today': {'answers': 3, 'need_answers': 5, 'done': false},
    'freezes': 2,
    'next_milestone': 7,
    'week': [
      for (final s in [
        'done',
        'freeze',
        'today',
        'future',
        'future',
        'future',
        'future',
      ])
        {'state': s},
    ],
  });

  @override
  Future<void> refresh() async {}
}

/// Home Worker answer (sample): the bac countdown banner only; the game
/// slides are added by the app.
final harnessHomeJson = jsonEncode({
  'v': 1,
  'new_student': false,
  'spotlight': <Object?>[],
  'shelves': <Object?>[],
});

String harnessWorldTitle(String lang) =>
    '${(_svtChapter['title'] as Map)[lang == 'fr' ? 'ar' : lang]}';

/// Tonight's Night Battle: in 3 hours (sample).
NbGame harnessNbGame(DateTime now) => NbGame(
  id: 'nb-sample-se',
  streams: const ['se'],
  subject: 'physics',
  startsAt: now.toUtc().add(const Duration(hours: 3)),
  n: 15,
);

const harnessFlags = Phase2Flags(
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

Future<void> settleApp(WidgetTester t, {int n = 15}) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps the whole app (set the view size first). [guest] = signed in as a
/// guest bac SE student; otherwise onboarding shows. [start] = a route to
/// open. [extra] = more provider overrides (e.g. channels / challenge fakes);
/// [prefs] = more saved settings.
Future<(AppDatabase, Completer<Uint8List>)> pumpHarnessApp(
  WidgetTester t, {
  required String lang,
  bool guest = true,
  String? start,
  Phase2Flags flags = harnessFlags,
  List<Override> Function(SharedPreferences prefs, AppDatabase db)? extra,
  Map<String, Object> prefs = const {},
  // false = no Night Battle tonight (goldens: Home's «Ce soir» card depends on the time of day)
  bool nbTonight = true,
}) async {
  final now = DateTime.now();
  final hang = Completer<Uint8List>();
  final db = (await t.runAsync(harnessDb))!;
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'ui_language': lang,
    ...prefs,
    // the student acted on tonight's slide: the Night Battle Home card
    SpotActed.key: ['g_nb_nb-sample-se'],
    // the guest's cached get_me (SAMPLE made-up username)
    'server_stats': jsonEncode({
      'username': 'swift_comet42',
      'xp': 0,
      'current_streak': 6,
    }),
    'server_stats_at': DateTime.now().toIso8601String(),
    // levels 1-3 of SVT world 2 played (sample stars)
    'games_v1:levels:$svt': jsonEncode({
      for (var n = 1; n <= 3; n++)
        'chapter_02:$n': LevelRecord(
          stars: n == 3 ? 1 : 3 - n % 2,
          best: 8,
          plays: 1,
        ).toJson(),
    }),
    // last level played (Home «Continue» row)
    'games_v1:last': jsonEncode(
      LastPlayed(
        moduleId: svt,
        chapterRef: 'chapter_02',
        level: 4,
        worldNumber: 2,
        worldTitle: harnessWorldTitle(lang),
        subject: 'svt',
      ).toJson(),
    ),
  });
  final saved = await SharedPreferences.getInstance();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(saved),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        onboardingStatusProvider.overrideWithValue(
          guest ? OnboardingStatus.done : OnboardingStatus.needed,
        ),
        if (guest) ...[
          authGatewayProvider.overrideWithValue(
            HarnessAuth(const AuthView.user('guest-sample', isGuest: true)),
          ),
          phase2FlagsProvider.overrideWithValue(flags),
          isBacProvider.overrideWithValue(true),
          bacStreamProvider.overrideWithValue('se'),
        ],
        // release build look: no founder tools
        founderToolsProvider.overrideWithValue(false),
        appDatabaseProvider.overrideWithValue(db),
        duelPoolStoreProvider.overrideWithValue(harnessCdn(db, hang)),
        streakProvider.overrideWith(HarnessStreak.new),
        homeTokenProvider.overrideWithValue(() => 'tok'),
        homeFetchProvider.overrideWithValue(
          (u, h) async => http.Response(harnessHomeJson, 200),
        ),
        nbNowProvider.overrideWithValue(DateTime.now),
        nbTonightProvider.overrideWith(
          (ref) async => nbTonight
              ? NbTonight(
                  status: NbStatus.game,
                  game: harnessNbGame(now),
                  day: algiersDay(now),
                )
              : NbTonight(status: NbStatus.noGame, day: algiersDay(now)),
        ),
        ...?extra?.call(saved, db),
      ],
      child: const KampusLinkApp(),
    ),
  );
  await settleApp(t);
  if (start != null) {
    harnessRouter(t).go(start);
    await settleApp(t);
  }
  return (db, hang);
}

GoRouter harnessRouter(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Router<Object>).first))
        .read(routerProvider);

/// Stops the app (timers, the hanging CDN call) and closes [db].
Future<void> closeHarnessApp(
  WidgetTester t, {
  AppDatabase? db,
  Completer<Uint8List>? hang,
}) async {
  await t.pumpWidget(const SizedBox());
  hang?.complete(Uint8List(0));
  await t.pump(const Duration(seconds: 25));
  if (db != null) await t.runAsync(db.close);
}
