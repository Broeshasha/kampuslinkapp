// Google Play store pictures, made from the REAL app screens (real widgets, faked network), in Arabic, French and
// English. Run by tools/store/make_screenshots.ps1 (or .sh), which then flattens them (no alpha) and checks sizes:
//
//   flutter test test_store/store_screens_test.dart --update-goldens
//
// 1. RAW: 8 app screens per language, 360x760 dp at 3x  -> build/store_raw/NN_<lang>.png (not committed)
// 2. COMPOSE: navy #14213D frame, one big caption (white + amber #FFB703), the phone screen below
//                                                         -> store/play/screenshots/<lang>/NN_<name>.png (1080x1920)
// 3. FEATURE GRAPHIC: icon + "فهمت / Fhemt" + one line   -> store/play/feature_graphic/feature_graphic_<lang>.png
//    (1024x500). The icon is store/play/icon/icon_512.png, else assets/brand/icon_full.svg, else a drawn
//    placeholder (navy rounded square, thin amber frame, white Arabic ڡ with an amber 4-point sparkle as its dot).
//
// HONESTY (users are minors): no fake player counts, no "#1". The Night Battle board shows only "You" and names
// marked Demo / Démo / تجريبي. The bot is labelled as a bot by the app itself. Scores, streak and progress are SAMPLE
// values of the one student on the screen. Content: real CDN content (physics 3002 lesson titles, lessons 500-501,
// mock exam 73 exercise 1 = real bac 2025 exercise; tools/store/make_fixtures.py) and the reviewed SVT chapter 2
// items (test_screens/fixtures/games_svt_ch2.json).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/app/router.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/config/founder.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/game_bot.dart';
import 'package:kampuslink/data/games/game_progress.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/games/world_builder.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/home/spot_acted.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reminders/exact_reminders.dart';
import 'package:kampuslink/data/reminders/nb_alarms.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_notifier.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/data/reminders/reminder_texts.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:kampuslink/features/assess/exam_pages.dart';
import 'package:kampuslink/features/daily5/daily5_page.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/night_battle/nb_game_page.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/features/reminders/reminders_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_screens/games_fixtures.dart';
import '../test_screens/nb_fixtures.dart' show nbSessionWith;

// ------------------------------------------------------------------ what the pictures say

const navy = Color(0xFF14213D);
const amber = Color(0xFFFFB703);
const langs = ['ar', 'fr', 'en'];

/// (file name, caption per language). [[...]] = the amber words. Each caption was checked against the code
/// (see store/play/README.md, "Honesty check").
const shots = <(String, Map<String, String>)>[
  ('01_night_battle', {
    'en': 'Live at [[20:30]], Saturday to Thursday, with students across Algeria',
    'fr': "En direct à [[20:30]], du samedi au jeudi, avec des élèves de toute l'Algérie",
    'ar': 'مباشرةً على [[20:30]]، من السبت إلى الخميس، مع تلاميذ من كل الجزائر',
  }),
  ('02_game_vs_bot', {
    'en': 'Learn by playing: [[levels]] chapter by chapter',
    'fr': 'Apprends en jouant : des [[niveaux]] chapitre par chapitre',
    'ar': 'تعلّم وأنت تلعب: [[مستويات]] لكل وحدة',
  }),
  ('03_daily5_streak', {
    'en': '[[5]] bac-level questions a day. Build your habit',
    'fr': '[[5]] questions niveau bac par jour. Prends l’habitude',
    'ar': '[[5]] أسئلة بمستوى البكالوريا كل يوم. اجعلها عادة',
  }),
  ('04_lessons_stream', {
    'en': 'Lessons made for [[your stream]]',
    'fr': 'Des cours faits pour [[ta filière]]',
    'ar': 'دروس مصمَّمة [[لشعبتك]]',
  }),
  ('05_flash_cards', {
    'en': 'Revise in [[2 minutes]], anywhere',
    'fr': 'Révise en [[2 minutes]], partout',
    'ar': 'راجع في [[دقيقتين]]، أينما كنت',
  }),
  ('06_mock_exams', {
    'en': 'Mock bac exams with [[step-by-step solutions]]',
    'fr': 'Des bacs blancs avec [[corrigés détaillés]]',
    'ar': 'بكالوريا تجريبية مع [[حلول مفصّلة]]',
  }),
  ('07_offline', {
    'en': 'Download once, study [[without internet]]',
    'fr': 'Télécharge une fois, révise [[sans internet]]',
    'ar': 'حمّل مرة واحدة، وادرس [[دون إنترنت]]',
  }),
  ('08_reminders', {
    'en': 'Reminders at [[your time]]. Never at night, in class or at Maghrib',
    'fr': 'Des rappels à [[ton heure]]. Jamais la nuit, en cours ou au Maghrib',
    'ar': 'تذكير في [[وقتك]]: لا في الليل، ولا أثناء الدراسة، ولا عند المغرب',
  }),
];

const featureLine = {
  'en': 'Bac 2027: learn, play, succeed',
  'fr': 'Bac 2027 : apprends, joue, réussis',
  'ar': 'بكالوريا 2027: تعلّم، العب، انجح',
};

/// Names on the Night Battle board: only "You" and names marked as demo.
String demoName(String lang, int k) => switch (lang) {
  'ar' => 'تجريبي $k',
  'fr' => 'Démo $k',
  _ => 'Demo $k',
};

String youName(String lang) => switch (lang) {
  'ar' => 'أنت',
  'fr' => 'Toi',
  _ => 'You',
};

// ------------------------------------------------------------------ fonts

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
    ('KaTeX_Main', ['Regular', 'Bold', 'Italic', 'BoldItalic']),
    ('KaTeX_Math', ['Italic', 'BoldItalic']),
    ('KaTeX_AMS', ['Regular']),
    ('KaTeX_Size1', ['Regular']),
    ('KaTeX_Size2', ['Regular']),
    ('KaTeX_Size3', ['Regular']),
    ('KaTeX_Size4', ['Regular']),
  ]) {
    await _font('packages/flutter_math_fork/$fam', [for (final f in files) '$k/$fam-$f.ttf']);
  }
  // emoji (the phone has its own; Windows' font stands in for the pictures)
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

// ------------------------------------------------------------------ content

const svt = 3001, physics = 3002, philosophy = 3006;
const svtLessons = [9501, 9502, 9503];

final _svtFixture =
    jsonDecode(File('test_screens/fixtures/games_svt_ch2.json').readAsStringSync()) as Map<String, dynamic>;
Map<String, dynamic> get _svtChapter => (_svtFixture['chapter'] as Map).cast<String, dynamic>();
List<Map<String, dynamic>> get _svtQuestions => (_svtFixture['questions'] as List).cast<Map<String, dynamic>>();

final _physicsBundle =
    jsonDecode(File('test_store/fixtures/physics_3002_bundle.json').readAsStringSync()) as Map<String, dynamic>;
final _exam = jsonDecode(File('test_store/fixtures/physics_exam_73.json').readAsStringSync()) as Map<String, dynamic>;

/// SVT (3001): the reviewed chapter 2 items as 3 lessons (the cards feed the Reels).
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
          'unit': {'number': 2, 'ref': 'chapter_02', 'title': title},
          'i18n': {
            for (final lang in ['ar', 'en'])
              lang: {
                'title': '${title[lang]} (${l + 1})',
                'blocks': [
                  {'id': 'b1', 'type': 'paragraph', 'content': '${title[lang]}'},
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
                    for (final lang in ['ar', 'en'])
                      lang: {'front': cards[c][lang]['front'], 'back': cards[c][lang]['back']},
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

Future<AppDatabase> _appDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  final imp = BundleImporter(db);
  await imp.importBundle(_svtBundle());
  await imp.importBundle(_physicsBundle);
  // the student: SVT lesson 1 done, physics lessons 500 done and 501 opened (SAMPLE progress)
  for (final id in [svtLessons.first, 500]) {
    await db.into(db.lessonProgress).insert(
      LessonProgressCompanion.insert(
        lessonId: Value(id),
        completed: const Value(true),
        score: const Value(4),
        completedAt: Value(DateTime.utc(2026, 12, 3)),
      ),
    );
  }
  await db.into(db.readingPositions).insert(
    ReadingPositionsCompanion.insert(lessonId: const Value(501), blockId: 'b1', progress: 0.3, updatedAt: DateTime.utc(2026, 12, 4)),
  );
  return db;
}

/// The CDN: SVT has its game pool; the other subjects none (never the real network).
DuelPoolStore _cdn(AppDatabase db) {
  final files = <String, Uint8List>{};
  final blob = Uint8List.fromList(utf8.encode(jsonEncode({'entries': _svtPool()})));
  final sha = sha256.convert(blob).toString();
  files['v1/b/$sha.json'] = blob;
  files['v1/m/$svt/manifest.json'] = Uint8List.fromList(utf8.encode(jsonEncode({
    'duels': [
      {'chapter_ref': 'chapter_02', 'path': 'v1/b/$sha.json', 'sha256': sha},
    ],
  })));
  for (final id in [physics, philosophy]) {
    files['v1/m/$id/manifest.json'] = Uint8List.fromList(utf8.encode(jsonEncode({'duels': []})));
  }
  return DuelPoolStore(
    db: db,
    manifestPath: (id) => 'v1/m/$id/manifest.json',
    get: (url) async {
      final f = files.entries.where((e) => url.path.endsWith(e.key)).firstOrNull;
      if (f == null) throw Exception('404 ${url.path}');
      return f.value;
    },
  );
}

// ------------------------------------------------------------------ fakes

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

/// SAMPLE streak of the student on the screen: 6 days, 3/5 answers today.
class _Streak extends StreakController {
  @override
  Future<StreakInfo?> build() async => StreakInfo.fromJson({
    'rule': 'qualify',
    'current': 6,
    'today': {'answers': 3, 'need_answers': 5, 'done': false},
    'freezes': 2,
    'next_milestone': 7,
    'week': [
      for (final s in ['done', 'freeze', 'today', 'future', 'future', 'future', 'future']) {'state': s},
    ],
  });

  @override
  Future<void> refresh() async {}
}

class _Outbox implements OutboxRepository {
  @override
  Future<String> enqueue(String kind, Map<String, Object?> payload, {String? replaceKey}) async => 'op';

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Stage extends UnlockController {
  @override
  UnlockState build() => UnlockState(stage: 3);
}

class _Stats extends ServerStatsController {
  @override
  AsyncValue<Map<String, dynamic>?> build() =>
      const AsyncData({'username': 'swift_comet42', 'academic_year': '3AS', 'xp': 1240, 'current_streak': 6});
}

class _Phone implements ReminderNotifier {
  @override
  Future<void> init(void Function(String?, String?) onTap) async {}
  @override
  Future<bool> enabled() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancelAll() async {}
  @override
  Future<void> schedule(List<ReminderSlot> slots, ReminderTexts texts) async {}
  @override
  Future<String?> launchPayload() async => null;
}

/// A phone that allows exact alarms (no "may come late" line).
class _Exact implements NbAlarms {
  @override
  Future<bool?> exactAllowed() async => true;
  @override
  Future<bool> isShowing(int id) async => false;
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<void> schedule(int id, DateTime at, String title, String body, String payload,
      {required String channelName, required String channelDescription}) async {}
  @override
  Future<void> showNow(int id, String title, String body, String payload,
      {required String channelName, required String channelDescription}) async {}
}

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

// ------------------------------------------------------------------ screen helpers

/// Phone screen of the raw pictures: 360x760 dp at 3x = 1080x2280 px.
const rawSize = Size(360, 760);
const rawDpr = 3.0;

void _phone(WidgetTester t, {double height = 760}) {
  t.view.physicalSize = Size(rawSize.width, height) * rawDpr;
  t.view.devicePixelRatio = rawDpr;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, {int n = 15}) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

GoRouter _router(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Router<Object>).first)).read(routerProvider);

/// The whole app (router, shell, tab bar), signed in as a guest bac SE student.
Future<AppDatabase> _app(WidgetTester t, String lang, {String? start, bool online = true}) async {
  _phone(t);
  final now = DateTime.now();
  final db = (await t.runAsync(_appDb))!;
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'ui_language': lang,
    SpotActed.key: ['g_nb_nb-store-se'],
    'server_stats': jsonEncode({'username': 'swift_comet42', 'xp': 0, 'current_streak': 6}),
    'server_stats_at': DateTime.now().toIso8601String(),
    'games_v1:levels:$svt': jsonEncode({
      for (var n = 1; n <= 3; n++) 'chapter_02:$n': LevelRecord(stars: n == 3 ? 1 : 3 - n % 2, best: 8, plays: 1).toJson(),
    }),
    'games_v1:last': jsonEncode(LastPlayed(
      moduleId: svt,
      chapterRef: 'chapter_02',
      level: 4,
      worldNumber: 2,
      worldTitle: '${(_svtChapter['title'] as Map)[lang == 'fr' ? 'ar' : lang]}',
      subject: 'svt',
    ).toJson()),
  });
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
        onboardingStatusProvider.overrideWithValue(OnboardingStatus.done),
        authGatewayProvider.overrideWithValue(_Auth(const AuthView.user('guest-sample', isGuest: true))),
        phase2FlagsProvider.overrideWithValue(_flags),
        isBacProvider.overrideWithValue(true),
        bacStreamProvider.overrideWithValue('se'),
        founderToolsProvider.overrideWithValue(false),
        appDatabaseProvider.overrideWithValue(db),
        duelPoolStoreProvider.overrideWithValue(_cdn(db)),
        streakProvider.overrideWith(_Streak.new),
        homeTokenProvider.overrideWithValue(() => 'tok'),
        homeFetchProvider.overrideWithValue(
          (u, h) async => http.Response(jsonEncode({'v': 1, 'new_student': false, 'spotlight': [], 'shelves': []}), 200),
        ),
        nbNowProvider.overrideWithValue(DateTime.now),
        nbTonightProvider.overrideWith(
          (ref) async => NbTonight(
            status: NbStatus.game,
            game: NbGame(id: 'nb-store-se', streams: const ['se'], subject: 'physics',
                startsAt: now.toUtc().add(const Duration(hours: 3)), n: 15),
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
  return db;
}

Future<void> _closeApp(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 25));
  await t.runAsync(db.close);
}

/// One page outside the router (app theme, signed-in bac student).
Future<void> _page(
  WidgetTester t,
  String lang,
  Widget page, {
  Map<String, Object> prefs = const {},
  Future<void> Function(AppDatabase db)? seed,
  bool appTheme = true,
  int wait = 6,
  double height = 760,
}) async {
  _phone(t, height: height);
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
  addTearDown(db.close);
  if (seed != null) await t.runAsync(() => seed(db));
  final starter = File('test_screens/fixtures/starter_se.json').readAsBytesSync();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(p),
        bacStreamProvider.overrideWithValue('se'),
        streakProvider.overrideWith(_Streak.new),
        unlockProvider.overrideWith(_Stage.new),
        phase2FlagsProvider.overrideWithValue(_flags),
        founderToolsProvider.overrideWithValue(false),
        reminderNotifierProvider.overrideWithValue(_Phone()),
        nbAlarmsProvider.overrideWithValue(_Exact()),
        homeFetchProvider.overrideWithValue((u, h) async => throw Exception('offline')),
        coreLoopRepositoryProvider.overrideWithValue(CoreLoopRepository(
          outbox: _Outbox(),
          now: () => DateTime.utc(2026, 12, 15, 17),
          fetch: (_) async => starter,
        )),
        appDatabaseProvider.overrideWithValue(db),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        isSignedInProvider.overrideWithValue(true),
        isGuestProvider.overrideWithValue(false),
        catalogValueProvider.overrideWithValue(null),
        isBacProvider.overrideWithValue(true),
        serverStatsProvider.overrideWith(_Stats.new),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme ? AppTheme.light : null,
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  for (var i = 0; i < wait; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// A view in the Fhemt frame (as the app shows it), no providers needed.
Future<void> _view(WidgetTester t, String lang, Widget body, {bool page = false, int wait = 6}) async {
  _phone(t);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    locale: Locale(lang),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: page ? body : FhemtFrame(child: Scaffold(body: body)),
  ));
  await _frames(t, wait);
}

Future<void> _raw(WidgetTester t, String name) =>
    expectLater(find.byType(MaterialApp).first, matchesGoldenFile('../build/store_raw/$name.png'));

// ------------------------------------------------------------------ the 8 screens

/// Night Battle live board after a question: SAMPLE session; names are "You" + Demo names, no player count.
Widget nbBoard(String lang) {
  final server = DateTime.utc(2026, 12, 17, 19, 40).millisecondsSinceEpoch;
  final names = [for (var k = 1; k <= 10; k++) k == 6 ? youName(lang) : demoName(lang, k)];
  return NbGameView(
    session: nbSessionWith([
      {
        't': 'q', 'i': 7, 'n': 20, 'round': 'core', 'kind': 'concept',
        'text': r'احسب نهاية الدالة \(f(x)=\frac{2x+1}{x-3}\) عندما يؤول \(x\) إلى \(+\infty\)',
        'opts': [r'\(2\)', r'\(0\)', r'\(+\infty\)', r'\(-\frac{1}{3}\)'],
        'read_ms': 4000, 'ans_ms': 15000, 't_open': server - 2000, 'bac': null,
      },
      {'t': 'reveal', 'i': 7, 'correct': 0, 'dist': <int>[], 'right': 0,
        'me': [1, 168, 1460, 6, 3, 4, 48, names[4], 30, names[6], 30]},
      {'t': 'top', 'i': 7, 'top10': [
        for (var k = 0; k < 10; k++) {'n': names[k], 'a': null, 's': 1610 - k * 30},
      ], 't10': 1340},
    ]),
  );
}

Widget botGame(String lang) {
  final g = GamesStrings(lang);
  final s = gamesSession(lang, LevelMode.classic);
  s.answer(s.items[0].correct);
  return LevelGameView(
    session: s,
    accent: FhemtColors.light.chapter(FSubject.svt, 1),
    botName: g.botName(24),
    botLevel: 24,
    botLine: g.botHello(GameBot.tier(24), respectful: false),
    botTalks: true,
    onFinished: (_) {},
    onLeave: () {},
  );
}

Future<void> seedExam(AppDatabase db) async {
  final store = AssessStore(db, OutboxRepository(db));
  final header = (_exam['header'] as Map).cast<String, dynamic>();
  final paper = (_exam['paper'] as Map).cast<String, dynamic>();
  await store.applyManifest(
    physics,
    {'practice': const [], 'exams': [header]},
    fetchPractice: (_) async => const [],
    fetchPaper: (_) async => paper,
  );
  final ex = (paper['exercises'] as List).first as Map;
  final parts = (ex['parts'] as List).cast<Map>();
  final now = DateTime.now();
  await store.saveAttempt(ExamAttempt(
    attemptId: 'a1',
    paperId: header['id'] as int,
    status: AttemptStatus.finished,
    startedAt: now.subtract(const Duration(minutes: 50)),
    finishedAt: now,
    at: now,
    // SAMPLE self-check of the student on the screen
    scores: {for (final p in parts.take(4)) '${ex['id']}/${p['id']}': (p['points'] as num).toDouble()},
  ));
}

void main() {
  setUpAll(_loadFonts);

  for (final lang in langs) {
    testWidgets('raw 01 night battle $lang', (t) async {
      await _view(t, lang, nbBoard(lang), page: true, wait: 8);
      await _raw(t, '01_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('raw 02 bot game $lang', (t) async {
      await _view(t, lang, botGame(lang), wait: 6);
      await _raw(t, '02_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('raw 03 daily5 done $lang', (t) async {
      await _page(t, lang, const Daily5Page(), appTheme: false, wait: 25, prefs: {
        daily5ProgressKey: jsonEncode({'day': '2026-12-15', 'answers': [0, 0, 0, 0, 1], 'done': true, 'score': 4}),
      });
      await _raw(t, '03_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('raw 04 physics lessons $lang', (t) async {
      final db = await _app(t, lang, start: '/modules/$physics');
      await _raw(t, '04_$lang');
      await _closeApp(t, db);
    });

    testWidgets('raw 05 reels $lang', (t) async {
      final db = await _app(t, lang, start: '/reels');
      await _settle(t, n: 10);
      await _raw(t, '05_$lang');
      await _closeApp(t, db);
    });

    testWidgets('raw 06 exam correction $lang', (t) async {
      await _page(t, lang, const ExamPage(paperId: 73, attemptId: 'a1'), seed: seedExam, wait: 10);
      // the first question (I-1) at the top, its solution below it
      final first = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains('(I-1)')).first;
      await Scrollable.ensureVisible(t.element(first), alignment: 0.02);
      await _frames(t, 6);
      await _raw(t, '06_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('raw 07 offline lesson $lang', (t) async {
      final db = await _app(t, lang, start: '/modules/$physics/lesson/501', online: false);
      await _settle(t, n: 10);
      await _raw(t, '07_$lang');
      await _closeApp(t, db);
    });

    testWidgets('raw 08 reminders $lang', (t) async {
      await _page(t, lang, const RemindersPage(), wait: 10, prefs: {
        reminderStateKey: jsonEncode(const ReminderState(enabled: true, studyTime: '18:30').toJson()),
      });
      // the quiet line ("never at night, in class or at Maghrib") at the bottom edge: the DEBUG-only test button
      // under it (hidden in release builds) stays off screen
      final quiet = find.byWidgetPredicate((w) => w is RichText &&
          RegExp('Maghrib|المغرب').hasMatch(w.text.toPlainText())).last;
      await Scrollable.ensureVisible(t.element(quiet), alignment: 1.0);
      await _frames(t, 4);
      // a short page (Arabic) cannot scroll: end the picture just under the quiet line instead
      final bottom = t.getRect(quiet).bottom + 14;
      if (bottom < rawSize.height - 4) {
        t.view.physicalSize = Size(rawSize.width, bottom) * rawDpr;
        await _frames(t, 4);
      }
      await _raw(t, '08_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }

  // ---------------------------------------------------------------- compose 1080x1920
  for (final lang in langs) {
    for (var i = 0; i < shots.length; i++) {
      final (name, captions) = shots[i];
      testWidgets('store $name $lang', (t) async {
        final raw = File('build/store_raw/${(i + 1).toString().padLeft(2, '0')}_$lang.png');
        if (!raw.existsSync()) {
          markTestSkipped('no raw picture (run with --update-goldens)');
          return;
        }
        final image = await _decode(t, raw.readAsBytesSync());
        t.view.physicalSize = const Size(1080, 1920);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(StoreFrame(lang: lang, caption: captions[lang]!, shot: image));
        await t.pump();
        await expectLater(find.byType(StoreFrame), matchesGoldenFile('../store/play/screenshots/$lang/$name.png'));
      });
    }
  }

  // ---------------------------------------------------------------- feature graphic 1024x500
  for (final lang in langs) {
    testWidgets('feature graphic $lang', (t) async {
      final icon = await _icon(t);
      t.view.physicalSize = const Size(1024, 500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(FeatureGraphic(lang: lang, icon: icon));
      await t.pump();
      await expectLater(
        find.byType(FeatureGraphic),
        matchesGoldenFile('../store/play/feature_graphic/feature_graphic_$lang.png'),
      );
    });
  }
}

// ------------------------------------------------------------------ composition widgets

Future<ui.Image> _decode(WidgetTester t, Uint8List bytes) async => (await t.runAsync(() async {
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}))!;

/// The real icon when it exists (PNG from the icon job, else the brand SVG); null = the drawn placeholder.
Future<ui.Image?> _icon(WidgetTester t) async {
  final png = File('store/play/icon/icon_512.png');
  if (png.existsSync()) return _decode(t, png.readAsBytesSync());
  final svg = File('assets/brand/icon_full.svg');
  if (svg.existsSync()) {
    return t.runAsync(() async {
      final info = await vg.loadPicture(SvgStringLoader(svg.readAsStringSync()), null);
      final s = 512 / math.max(info.size.width, info.size.height);
      final rec = ui.PictureRecorder();
      Canvas(rec)
        ..scale(s)
        ..drawPicture(info.picture);
      info.picture.dispose();
      return rec.endRecording().toImage(512, 512);
    });
  }
  return null;
}

/// "text [[amber]] text" -> spans.
List<TextSpan> _spans(String caption, TextStyle base) {
  final out = <TextSpan>[];
  final re = RegExp(r'\[\[(.+?)\]\]');
  var at = 0;
  for (final m in re.allMatches(caption)) {
    if (m.start > at) out.add(TextSpan(text: caption.substring(at, m.start), style: base));
    out.add(TextSpan(text: m.group(1), style: base.copyWith(color: amber)));
    at = m.end;
  }
  if (at < caption.length) out.add(TextSpan(text: caption.substring(at), style: base));
  return out;
}

/// Biggest font size (<= [max]) at which [caption] fits [lines] lines of [width].
double fitCaption(String caption, String lang, double width, {double max = 76, int lines = 3}) {
  final dir = lang == 'ar' ? TextDirection.rtl : TextDirection.ltr;
  for (var size = max; size > 30; size -= 2) {
    final p = TextPainter(
      text: TextSpan(children: _spans(caption, captionStyle(size))),
      textDirection: dir,
      textAlign: TextAlign.center,
      maxLines: lines,
    )..layout(maxWidth: width);
    final fits = !p.didExceedMaxLines && p.width <= width;
    p.dispose();
    if (fits) return size;
  }
  return 30;
}

TextStyle captionStyle(double size) => TextStyle(
  fontFamily: 'Cairo',
  fontWeight: FontWeight.w700,
  fontSize: size,
  height: 1.3,
  color: Colors.white,
);

/// 1080x1920: navy background, the caption on top, the phone screen below.
class StoreFrame extends StatelessWidget {
  const StoreFrame({super.key, required this.lang, required this.caption, required this.shot});

  final String lang;
  final String caption;
  final ui.Image shot;

  static const captionTop = 70.0, captionHeight = 330.0, sidePad = 70.0;
  static const phoneTop = 430.0, phoneHeight = 1430.0, border = 10.0;

  @override
  Widget build(BuildContext context) {
    final dir = lang == 'ar' ? TextDirection.rtl : TextDirection.ltr;
    const width = 1080 - 2 * sidePad;
    final size = fitCaption(caption, lang, width);
    final phoneWidth = phoneHeight * shot.width / shot.height;
    return Directionality(
      textDirection: dir,
      child: ColoredBox(
        color: navy,
        child: Stack(
          children: [
            // a soft lighter glow behind the phone
            Positioned(
              left: -200,
              right: -200,
              top: 900,
              height: 1400,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(colors: [const Color(0xFF22345E), navy.withValues(alpha: 0)]),
                ),
              ),
            ),
            Positioned(
              left: sidePad,
              right: sidePad,
              top: captionTop,
              height: captionHeight,
              child: Center(
                child: Text.rich(
                  TextSpan(children: _spans(caption, captionStyle(size))),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                ),
              ),
            ),
            Positioned(
              top: phoneTop,
              left: (1080 - phoneWidth) / 2 - border,
              width: phoneWidth + 2 * border,
              height: phoneHeight + 2 * border,
              child: Container(
                padding: const EdgeInsets.all(border),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1426),
                  borderRadius: BorderRadius.circular(64),
                  border: Border.all(color: const Color(0xFF2E4373), width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 40, offset: Offset(0, 16))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(54),
                  child: RawImage(image: shot, fit: BoxFit.fill, filterQuality: FilterQuality.high),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 1024x500: navy, the icon, فهمت / Fhemt and one line.
class FeatureGraphic extends StatelessWidget {
  const FeatureGraphic({super.key, required this.lang, this.icon});

  final String lang;
  final ui.Image? icon;

  @override
  Widget build(BuildContext context) {
    final rtl = lang == 'ar';
    final iconBox = SizedBox(
      width: 300,
      height: 300,
      child: icon == null
          ? const CustomPaint(painter: IconPlaceholder())
          : ClipRRect(borderRadius: BorderRadius.circular(66), child: RawImage(image: icon, fit: BoxFit.contain)),
    );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          textDirection: TextDirection.ltr,
          children: [
            const Text('Fhemt', textDirection: TextDirection.ltr,
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 84, height: 1.1,
                    color: Colors.white)),
            Container(width: 3, height: 70, margin: const EdgeInsets.symmetric(horizontal: 26), color: amber),
            const Text('فهمت', textDirection: TextDirection.rtl,
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 84, height: 1.1,
                    color: Colors.white)),
          ],
        ),
        const SizedBox(height: 18),
        Text(featureLine[lang]!,
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w600, fontSize: 40, height: 1.3,
                color: amber)),
      ],
    );
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: ColoredBox(
        color: navy,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 80),
          child: Row(
            children: [
              iconBox,
              const SizedBox(width: 64),
              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: text)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder icon from the brand description: navy rounded square, thin amber frame, a white Arabic ڡ (feh
/// without its dot) and an amber 4-point sparkle as the dot. The icon job replaces it (icon_512.png / icon_full.svg).
class IconPlaceholder extends CustomPainter {
  const IconPlaceholder();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.22));
    canvas.drawRRect(r, Paint()..color = const Color(0xFF1B2B4F));
    canvas.drawRRect(
      r.deflate(s * 0.045),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.018
        ..color = amber,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: 'ڡ',
        style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: s * 0.62, height: 1,
            color: Colors.white),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    tp.paint(canvas, Offset((s - tp.width) / 2, s * 0.5 - tp.height * 0.5 + s * 0.06));
    tp.dispose();
    _sparkle(canvas, Offset(s * 0.62, s * 0.26), s * 0.085);
  }

  void _sparkle(Canvas canvas, Offset c, double r) {
    final k = r * 0.28;
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k * 0.3, c.dy - k * 0.3, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k * 0.3, c.dy + k * 0.3, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k * 0.3, c.dy + k * 0.3, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k * 0.3, c.dy - k * 0.3, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = amber);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
