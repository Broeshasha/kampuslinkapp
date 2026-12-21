// Google Play store pictures, made from the REAL app screens (real widgets, faked network), in Arabic, French and
// English. Run by tools/store/make_screenshots.ps1 (or .sh), which then flattens them (no alpha) and checks sizes:
//
//   flutter test test_store/store_screens_test.dart --update-goldens
//
// 1. RAW: 8 app screens per language, 360x760 dp at 3x  -> build/store_raw/NN_<lang>.png (not committed)
// 2. COMPOSE: navy #14213D frame, one big caption (white + amber #FFB703), the phone screen below
//                                                         -> store/play/screenshots/<lang>/NN_<name>.png (1080x1920)
// 3. FEATURE GRAPHIC: the Fhemt mark (FhemtLogo, lib/ui/fhemt/fhemt_logo.dart, same drawing as the app icon)
//    + "Fhemt | فهمت" + one line             -> store/play/feature_graphic/feature_graphic_<lang>.png (1024x500)
//
// The 8 screens (app of Dec 2026: nav bar Home · Study · Play · Me): 01 Home (hero "Today's plan" + shelves),
// 02 Play tab, 03 Night Battle live board, 04 a lesson opened offline, 05 Reels, 06 a subject channel opened at
// "New messages", 07 Me (streak), 08 a mock exam with its solution.
//
// HONESTY (users are minors): no fake player counts, no "#1", no reaction / vote counts (the channel shows none).
// The Night Battle board shows only "You" and names marked Demo / Démo / تجريبي. The bot is labelled as a bot by the
// app itself. Scores, streak and progress are SAMPLE values of the one student on the screen (a generated
// pseudonym, no real name, no school, no wilaya). Content: real CDN content (physics 3002 lesson titles, lessons
// 500-501, mock exam 73 exercise 1 = real bac 2025 exercise; tools/store/make_fixtures.py), the reviewed SVT
// chapter 2 items (test_screens/fixtures/games_svt_ch2.json) and the channel builder's real physics posts
// (test_screens/fixtures/feed_se_physics.json).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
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
import 'package:kampuslink/core/logging/logger.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/channels/channel_reads.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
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
import 'package:kampuslink/data/reminders/reminder_texts.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:kampuslink/features/assess/exam_pages.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/night_battle/nb_game_page.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/level_game_view.dart';
import 'package:kampuslink/ui/fhemt/fhemt_logo.dart';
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
  // the new Home: hero "Today's plan" + shelves, nav bar Home · Study · Play · Me
  ('01_home', {
    'en': 'Every day, [[your plan]]: what to study next',
    'fr': 'Chaque jour, [[ton plan]] : quoi réviser ensuite',
    // "Every day, your plan: what to revise next"
    'ar': 'كل يوم [[خطتك]]: ماذا تراجع الآن',
  }),
  // the Play tab: tonight's Night Battle, quick match vs the (labelled) bot, the worlds of each subject
  ('02_play', {
    'en': 'Learn by playing: [[levels]] chapter by chapter',
    'fr': 'Apprends en jouant : des [[niveaux]] chapitre par chapitre',
    // "Learn while you play: levels for every unit"
    'ar': 'تعلّم وأنت تلعب: [[مستويات]] لكل وحدة',
  }),
  // Night Battle live board: "You" + Demo names only, no player count
  ('03_night_battle', {
    'en': 'Live at [[20:30]], Saturday to Thursday, with students across Algeria',
    'fr': "En direct à [[20:30]], du samedi au jeudi, avec des élèves de toute l'Algérie",
    // "Live at 20:30, from Saturday to Thursday, with students from all of Algeria"
    'ar': 'مباشرةً على [[20:30]]، من السبت إلى الخميس، مع تلاميذ من كل الجزائر',
  }),
  // a physics lesson opened with the phone offline (the offline strip shows)
  ('04_lesson_offline', {
    'en': 'Lessons for [[your stream]]. Download once, study offline',
    'fr': 'Des cours pour [[ta filière]]. Télécharge une fois, révise hors ligne',
    // "Lessons for your stream. Download them once and study without internet"
    'ar': 'دروس [[لشعبتك]]. حمّلها مرة واحدة وادرس دون إنترنت',
  }),
  // Reels: the 2-minute cards, full screen
  ('05_reels', {
    'en': 'Revise in [[2 minutes]], anywhere',
    'fr': 'Révise en [[2 minutes]], partout',
    // "Revise in two minutes, wherever you are"
    'ar': 'راجع في [[دقيقتين]]، أينما كنت',
  }),
  // a subject channel opened at the "New messages" line (read only: no chat)
  ('06_channels', {
    'en': 'Subject [[channels]]: questions and lessons. No chat',
    'fr': 'Des [[chaînes]] par matière : questions et cours. Sans discussion',
    // "Channels for your subjects: questions and lessons. No chat"
    'ar': '[[قنوات]] لموادك: أسئلة ودروس، بدون دردشة',
  }),
  // Me: the streak (5 answers a day keep it), bac countdown, readiness
  ('07_me_streak', {
    'en': '[[5]] bac-level questions a day. Build your habit',
    'fr': '[[5]] questions niveau bac par jour. Prends l’habitude',
    // "5 bac-level questions every day. Make it a habit"
    'ar': '[[5]] أسئلة بمستوى البكالوريا كل يوم. اجعلها عادة',
  }),
  // a mock exam after the self-check: the step-by-step solution
  ('08_mock_exams', {
    'en': 'Mock bac exams with [[step-by-step solutions]]',
    'fr': 'Des bacs blancs avec [[corrigés détaillés]]',
    // "Mock bac exams with detailed solutions"
    'ar': 'بكالوريا تجريبية مع [[حلول مفصّلة]]',
  }),
];

/// One line under the name on the feature graphic: what the app does, no promise of a result.
const featureLine = {
  'en': 'Bac 2027: learn, play, understand',
  'fr': 'Bac 2027 : apprends, joue, comprends',
  // "Bac 2027: learn, play, understand" (فهمت = "I understood")
  'ar': 'بكالوريا 2027: تعلّم، العب، افهم',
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

Future<void> loadStoreFonts() async {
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

// ------------------------------------------------------------------ channels

/// The physics channel: the builder's real output (test_screens/fixtures/feed_se_physics.json) moved so that the
/// newest post is one hour old. The student stopped reading after the 4th post: the feed opens at "New messages".
/// Reaction / vote counts: none (empty), so the pictures show no made-up numbers.
class _Channels {
  _Channels() {
    final raw = jsonDecode(File('test_screens/fixtures/feed_se_physics.json').readAsStringSync()) as Map<String, dynamic>;
    final posts = (raw['posts'] as List).cast<Map<String, dynamic>>();
    final last = DateTime.parse(posts.last['at'] as String);
    final shift = DateTime.now().subtract(const Duration(hours: 1)).difference(last);
    moved = [
      for (final p in posts) {...p, 'at': DateTime.parse(p['at'] as String).add(shift).toUtc().toIso8601String()},
    ];
    feed = jsonEncode({...raw, 'posts': moved});
  }

  final index = File('test_screens/fixtures/channels_index.json').readAsStringSync();
  late final List<Map<String, dynamic>> moved;
  late final String feed;

  Map<String, Object> prefs() => {
    myChannelsKey: jsonEncode({'se-physics': true}),
    ChannelReadStore.marksKey: jsonEncode({
      'se-physics': {'at': moved[3]['at'], 'post': moved[3]['id']},
    }),
    'channels_cache:v1/channels/index.json': index,
    'channels_cache:v1/channels/se-physics/feed.json': feed,
  };

  ChannelsRepository repo(SharedPreferences p) => ChannelsRepository(
    prefs: p,
    token: () => 'tok',
    http: (method, url, headers, [body]) async => http.Response.bytes(
      utf8.encode(
        url.path.endsWith('index.json')
            ? index
            : url.path.endsWith('se-physics/feed.json')
            ? feed
            : url.path.endsWith('feed.json')
            ? '{"posts":[]}'
            : '{}',
      ),
      200,
    ),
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
  channels: true,
  challenge: true,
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

/// Phone height in dp for the next screens (the listing set uses 616 = 1848 px + a 72 px status bar).
double storePhoneHeight = 760;

void _phone(WidgetTester t, {double? height}) {
  t.view.physicalSize = Size(rawSize.width, height ?? storePhoneHeight) * rawDpr;
  t.view.devicePixelRatio = rawDpr;
  addTearDown(t.view.reset);
}

Future<void> storeSettle(WidgetTester t, {int n = 15}) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> storeFrames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

GoRouter storeRouter(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(Router<Object>).first)).read(routerProvider);

/// The whole app (router, shell, tab bar), signed in as a guest bac SE student.
Future<AppDatabase> storeApp(
  WidgetTester t,
  String lang, {
  String? start,
  bool online = true,
  List<Override> extra = const [],
  Map<String, Object> extraPrefs = const {},
}) async {
  _phone(t);
  final now = DateTime.now();
  final db = (await t.runAsync(_appDb))!;
  final channels = _Channels();
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    ...channels.prefs(),
    ...extraPrefs,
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
        channelsRepositoryProvider.overrideWithValue(channels.repo(prefs)),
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
        ...extra,
      ],
      child: const KampusLinkApp(),
    ),
  );
  await storeSettle(t);
  if (start != null) {
    storeRouter(t).go(start);
    await storeSettle(t);
  }
  return db;
}

Future<void> storeCloseApp(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 25));
  await t.runAsync(db.close);
}

/// One page outside the router (app theme, signed-in bac student).
Future<void> storePage(
  WidgetTester t,
  String lang,
  Widget page, {
  Map<String, Object> prefs = const {},
  Future<void> Function(AppDatabase db)? seed,
  bool appTheme = true,
  int wait = 6,
  double? height,
  List<Override> extra = const [],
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
        ...extra,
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
Future<void> storeView(WidgetTester t, String lang, Widget body, {bool page = false, int wait = 6}) async {
  _phone(t);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    locale: Locale(lang),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: page ? body : FhemtFrame(child: Scaffold(body: body)),
  ));
  await storeFrames(t, wait);
}

Future<void> _raw(WidgetTester t, String name) async {
  // the DEBUG-only red strip (logged warnings of the faked platform) is never in a release build
  appLog.lastProblem.value = null;
  await t.pump();
  await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('../build/store_raw/$name.png'));
}

// ------------------------------------------------------------------ the 8 screens

/// Night Battle live board after a question: SAMPLE session; names are "You" + Demo names, no player count.
/// [name] gives the other players' names (demo names here, labelled bots in the listing set).
Widget nbBoard(String lang, {String Function(String lang, int k) name = demoName}) {
  final server = DateTime.utc(2026, 12, 17, 19, 40).millisecondsSinceEpoch;
  final names = [for (var k = 1; k <= 10; k++) k == 6 ? youName(lang) : name(lang, k)];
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
  setUpAll(loadStoreFonts);

  for (final lang in langs) {
    testWidgets('raw 01 home $lang', (t) async {
      final db = await storeApp(t, lang, start: '/home');
      await storeSettle(t, n: 10);
      await _raw(t, '01_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 02 play tab $lang', (t) async {
      final db = await storeApp(t, lang, start: '/play');
      await storeSettle(t, n: 10);
      await _raw(t, '02_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 03 night battle $lang', (t) async {
      await storeView(t, lang, nbBoard(lang), page: true, wait: 8);
      await _raw(t, '03_$lang');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('raw 04 offline lesson $lang', (t) async {
      final db = await storeApp(t, lang, start: '/modules/$physics/lesson/501', online: false);
      await storeSettle(t, n: 10);
      await _raw(t, '04_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 05 reels $lang', (t) async {
      final db = await storeApp(t, lang, start: '/reels');
      await storeSettle(t, n: 10);
      await _raw(t, '05_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 06 channel feed $lang', (t) async {
      final db = await storeApp(t, lang, start: '/home');
      storeRouter(t).push('/channels/se-physics');
      await storeSettle(t, n: 12);
      await _raw(t, '06_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 07 me streak $lang', (t) async {
      final db = await storeApp(t, lang, start: '/profile');
      await storeSettle(t, n: 10);
      await _raw(t, '07_$lang');
      await storeCloseApp(t, db);
    });

    testWidgets('raw 08 exam correction $lang', (t) async {
      await storePage(t, lang, const ExamPage(paperId: 73, attemptId: 'a1'), seed: seedExam, wait: 10);
      // the first question (I-1) at the top, its solution below it
      final first = find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains('(I-1)')).first;
      await Scrollable.ensureVisible(t.element(first), alignment: 0.02);
      await storeFrames(t, 6);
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
      t.view.physicalSize = const Size(1024, 500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(FeatureGraphic(lang: lang));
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

/// 1024x500: navy, the Fhemt mark (lib/ui/fhemt/fhemt_logo.dart = the launcher icon's drawing), فهمت / Fhemt
/// and one line.
class FeatureGraphic extends StatelessWidget {
  const FeatureGraphic({super.key, required this.lang});

  final String lang;

  @override
  Widget build(BuildContext context) {
    final rtl = lang == 'ar';
    // a thin lighter ring so the navy tile stands out from the navy background
    final iconBox = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(70),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 10))],
        border: Border.all(color: const Color(0xFF2E4373), width: 3),
      ),
      child: const FhemtLogo(size: 300),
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
