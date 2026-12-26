// Responsive check of every new (Phase 2) screen and of the older screens students use most
// (lesson reader, subject list, chapter page, profile, mock exam), real code and fake servers:
//   sizes: 360x640 small, 320x568 (= 360 wide with Android "display size: large"), 390x844 normal,
//          430x932 large, 344x882 foldable closed, 673x841 foldable open, 800x1280 tablet,
//          1280x800 tablet landscape, 844x390 phone landscape, 412x915 big phone,
//          1366x768 laptop, 1920x1080 desktop (the website)
//   text:  Android font scale 1.0, 1.3, 1.6
//   language: ar (right to left), fr, en (left to right)
// Collected and printed at the end (the test fails if any is found):
//   - OVERFLOW: a layout overflow (the yellow/black stripes) or any other layout error
//   - CUT: a text cut with "..." because it did not fit (some are on purpose; listed to decide)
//   - TAP: a button smaller than 48 dp (Android's rule), checked on 360x640 at text 1.0
//
//   flutter test test_screens/responsive_test.dart
//   flutter test test_screens/responsive_test.dart --update-goldens
//     also writes docs/claude/screens/resp_<screen>_<size>_x<text>_<lang>.png for
//     {small, large, tablet} x {1.0, 1.6} x {ar, fr}

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/assess/v2_assess.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/content/content_v2_study.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/challenge/challenge_repository.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/learning/quiz_repository.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/reminders/exact_reminders.dart';
import 'package:kampuslink/data/reminders/nb_alarms.dart';
import 'package:kampuslink/data/reminders/reminder_controller.dart';
import 'package:kampuslink/data/reminders/reminder_notifier.dart';
import 'package:kampuslink/data/reminders/reminder_state.dart';
import 'package:kampuslink/data/reminders/reminder_texts.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:kampuslink/features/assess/assess_entries.dart';
import 'package:kampuslink/features/assess/exam_pages.dart';
import 'package:kampuslink/features/assess/exam_step_page.dart';
import 'package:kampuslink/features/assess/practice_pages.dart';
import 'package:kampuslink/features/brain/start_here.dart';
import 'package:kampuslink/features/challenge/challenge_landing.dart';
import 'package:kampuslink/features/challenge/challenge_pages.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:kampuslink/features/daily5/daily5_page.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/daily5/fhemt_home_page.dart';
import 'package:kampuslink/features/lesson/lesson_reader_page.dart';
import 'package:kampuslink/features/modules/module_page.dart';
import 'package:kampuslink/features/modules/modules_page.dart';
import 'package:kampuslink/features/profile/profile_page.dart';
import 'package:kampuslink/features/reminders/reminders_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/streak.dart';
import 'package:kampuslink/ui/states.dart' show LoadingView;
import 'package:shared_preferences/shared_preferences.dart';

import '../test/features/v2_assess_data.dart';
import 'games_fixtures.dart';
import 'nb_fixtures.dart';
import 'old_screens_data.dart';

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

const sizes = {
  'small': Size(360, 640),
  'display_large': Size(320, 568),
  'normal': Size(390, 844),
  'large': Size(430, 932),
  'fold_closed': Size(344, 882),
  'fold_open': Size(673, 841),
  'tablet': Size(800, 1280),
  'tablet_land': Size(1280, 800),
  'phone_land': Size(844, 390),
  // responsive pass: a big phone and the website on a laptop / desktop
  'big_phone': Size(412, 915),
  'laptop': Size(1366, 768),
  'desktop': Size(1920, 1080),
};
const scales = [1.0, 1.3, 1.6];
const pictureSizes = {'small', 'large', 'tablet'};
final pictureScales = [1.0, 1.6];

class _Outbox implements OutboxRepository {
  @override
  Future<String> enqueue(String kind, Map<String, Object?> payload, {String? replaceKey}) async => 'op';

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Stage extends UnlockController {
  _Stage(this.n);
  final int n;
  @override
  UnlockState build() => UnlockState(stage: n);
}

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

/// Signed-in bac student numbers (what get_me sends; a made-up username, no names).
class _Stats extends ServerStatsController {
  @override
  AsyncValue<Map<String, dynamic>?> build() => const AsyncData({
    'username': 'swift_comet42',
    'speciality_name': 'علوم تجريبية',
    'academic_year': '3AS',
    'xp': 1240,
    'current_streak': 6,
  });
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

/// A phone that refuses exact alarms (Android 14+ default): the one-line note shows.
class _NoExact implements NbAlarms {
  @override
  Future<bool?> exactAllowed() async => false;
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

/// One screen of the check: how to build it, and what the fake phone/server has.
final _v2Practice = v2AssessId(3016, 'chapter_01', 'practice', 'chapter_01/p_01');
final _v2Paper = v2AssessId(3016, 'exams', 'exam', 'bac_2018_s1');

V2Server _v2Server(int module) => V2Server(module, {
  'chapter_01': module == 3009
      ? [frenchPractice('chapter_01/fr01_p01')]
      : [v2Practice('chapter_01/p_01'), v2Practice('chapter_01/p_02', position: 2)],
})..exams = module == 3009
    ? null
    : [
        v2Exam('bac_2018_s1'),
        v2Exam('mock_01', position: 2, ar: 'موضوع على نمط البكالوريا', en: 'Bac-style mock exam'),
      ];

Future<void> _seedV2(AppDatabase db, int module, {required bool papers}) async {
  final study = ContentV2Study(db, BundleImporter(db), _v2Server(module).call);
  final m = (await study.refreshModules()).single;
  await study.prepare(m);
  if (!papers) return;
  await study.examPapers(m);
  final store = AssessStore(db, OutboxRepository(db));
  final now = DateTime.now();
  for (final (id, status) in [('open', AttemptStatus.inProgress), ('done', AttemptStatus.finished)]) {
    await store.saveAttempt(ExamAttempt(
      attemptId: id,
      paperId: _v2Paper,
      status: status,
      startedAt: now.subtract(const Duration(minutes: 1)),
      finishedAt: status == AttemptStatus.finished ? now : null,
      at: now,
      scores: status == AttemptStatus.finished ? const {'ex1/q1': 4.5, 'ex2/q1': 8} : const {},
    ));
  }
}

class Screen {
  const Screen(this.build,
      {this.prefs = const {}, this.challenge = const {}, this.page = false, this.wait = 4, this.seed,
      this.v2, this.dark = false});
  final Widget Function(String lang) build;
  final Map<String, Object> prefs;

  /// What the fake kl-challenge Worker answers.
  final Map<String, Object?> challenge;

  /// The Content V2 server of a subject without V1 content.
  final V2Server Function()? v2;
  final bool dark;

  /// A whole page (own Scaffold); otherwise a view put in FhemtFrame + Scaffold.
  final bool page;

  /// Frames (100 ms) to let it load.
  final int wait;

  /// Older screen (app theme, signed-in bac student, local database filled by [seed]).
  final Future<void> Function(AppDatabase db)? seed;
}

void main() {
  setUpAll(_loadFonts);
  final starterBytes = File('test_screens/fixtures/starter_se.json').readAsBytesSync();
  final starter = jsonDecode(utf8.decode(starterBytes)) as Map<String, dynamic>;
  final feedText = File('test_screens/fixtures/feed_se_physics.json').readAsStringSync();
  final indexText = File('test_screens/fixtures/channels_index.json').readAsStringSync();
  final feed = jsonDecode(feedText) as Map;
  final index = jsonDecode(indexText) as Map;
  final qs = [
    for (final q in (starter['questions'] as List).cast<Map<String, dynamic>>()) {...q, 'id': q['id'] ?? 1},
  ];
  Map<String, Object?> challenge({required bool played}) => {
    'code': 'ABCD23', 'title': 'beat_me', 'subject': 'physics', 'size': 5, 'expired': false,
    'creator': {'name': 'swift_comet42', 'score': 4},
    'results': [
      {'name': 'swift_comet42', 'score': 4, 'me': false},
      if (played) {'name': 'calm_prism07', 'score': 5, 'me': true},
    ],
    'questions': qs,
  };
  // SAMPLE counts for the check (the app shows only what the Worker sends)
  final counts = jsonEncode({
    for (final p in asMaps(feed['posts']))
      '${p['id']}': {
        'reactions': {'👍': 14, '💡': 6},
        if (p['type'] == 'poll') ...{'my_choice': 1, 'poll_counts': [9, 21, 6, 4]},
      },
  });
  const day = '2026-12-15';

  final screens = <String, Screen>{
    // onboarding
    'stream_pick': Screen((_) => const StreamPickView(streams: [
      (code: 'SE', label: 'علوم تجريبية', icon: 'science', open: true, waiting: false),
      (code: 'M', label: 'رياضيات', icon: 'math', open: true, waiting: false),
      (code: 'MTM', label: 'تقني رياضي', icon: 'tools', open: true, waiting: false),
      (code: 'GE', label: 'تسيير واقتصاد', icon: 'trending', open: true, waiting: false),
      (code: 'LP', label: 'آداب وفلسفة', icon: 'book', open: false, waiting: true),
      (code: 'LE', label: 'لغات أجنبية', icon: 'languages', open: false, waiting: false),
    ])),
    'other_streams': Screen((_) => Align(
      alignment: Alignment.bottomCenter,
      child: OtherStreamsSheet(
        streams: const [
          (id: 77, label: 'تسيير واقتصاد · Gestion et économie'),
          (id: 78, label: 'آداب وفلسفة · Lettres et philosophie'),
          (id: 79, label: 'لغات أجنبية · Langues étrangères'),
        ],
        waiting: const {78},
        onNotify: (_) async => true,
      ),
    )),
    'username': Screen((_) => const UsernameView(suggestions: ['swift_comet42', 'calm_prism07', 'bold_atom11'])),
    'match_question': Screen((lang) => QuizGameView(mode: GameMode.firstMatch, autoAdvance: false,
        questions: daily5FromJson(starter, lang))),
    'match_result': Screen((_) => const MatchResultView(you: 4, bot: 3)),
    'reminder': Screen((_) => const SingleChildScrollView(child: ReminderPromptView())),
    // home (stage 1 = first day, stage 3 = channels + challenge shown)
    'home_stage1': Screen((_) => const FhemtHomePage(), page: true),
    'home_stage3': Screen((_) => const FhemtHomePage(), page: true),
    'streak_sheet': Screen((lang) => SingleChildScrollView(
      child: StreakSheetPreview(streak: 12, answersToday: 3, freezes: 2,
        week: const [StreakDay.done, StreakDay.freeze, StreakDay.done, StreakDay.today, StreakDay.empty,
               StreakDay.empty, StreakDay.empty],
        weekLabels: weekLabelsMonFirst(lang)),
    )),
    'milestone': Screen((_) => Center(child: Dialog(child: MilestoneCelebration(milestone: 7, onContinue: () {})))),
    // daily 5
    'daily5_question': Screen((_) => const Daily5Page(), page: true,
        prefs: {daily5ProgressKey: jsonEncode({'day': day, 'answers': [0, 1]})}),
    'daily5_answered': Screen((lang) => QuizGameView(mode: GameMode.daily5, autoAdvance: false,
        questions: daily5FromJson(starter, lang), startIndex: 2, initialAnswers: const [0, 1, 0],
        showFeedbackNow: true)),
    'daily5_done': Screen((_) => const Daily5Page(), page: true, wait: 18, prefs: {
      daily5ProgressKey: jsonEncode({'day': day, 'answers': [0, 0, 0, 0, 1], 'done': true, 'score': 4}),
    }),
    // nothing to show yet in the skill map / session / level check
    'start_here': Screen((_) => const StartHereView(moduleId: 3002)),
    // channels
    'join_channels': Screen((lang) => JoinChannelsView(channels: [
      for (final c in asMaps(index['channels']))
        if (c['kind'] == 'subject') FhemtChannel.fromJson(c, lang),
    ])),
    'channel_list': Screen((_) => const ChannelsPage(), page: true,
        prefs: {myChannelsKey: jsonEncode({'se-physics': false})}),
    'channel_feed': Screen((_) => const ChannelFeedPage(channelId: 'se-physics'), page: true, wait: 8,
        prefs: {myChannelsKey: jsonEncode({'se-physics': true})}),
    // challenge a friend
    'challenge_new': Screen((_) => const ChallengeCreatePage(), page: true),
    'challenge_card': Screen((_) => ChallengeShareView(challenge: Challenge(challenge(played: false)), score: 4)),
    'challenge_open': Screen((_) => const ChallengePlayPage(code: 'ABCD23'), page: true,
        challenge: challenge(played: false)),
    'challenge_result': Screen((_) => const ChallengePlayPage(code: 'ABCD23'), page: true,
        challenge: challenge(played: true)),
    'challenge_web': Screen((_) => ChallengeLandingPage(code: 'ABCD23',
        load: () async => {...challenge(played: false)}..remove('questions')), page: true),
    // games A-G (real reviewed SVT items, test_screens/games_fixtures.dart)
    for (final e in gamesScreens.entries) e.key: Screen(e.value),
    // older screens (1.4.x), real pages on a filled local database
    'lesson_ar': Screen((_) => const LessonReaderPage(moduleId: physicsModule, lessonId: lessonAr),
        page: true, seed: seedPhysics),
    'lesson_fr': Screen((_) => const LessonReaderPage(moduleId: physicsModule, lessonId: lessonFr),
        page: true, seed: seedPhysics),
    'subjects': Screen((_) => const ModulesPage(), page: true, seed: seedModules),
    'chapters': Screen((_) => const ModulePage(moduleId: physicsModule), page: true,
        seed: (db) async {
          await seedModules(db);
          await seedPhysics(db);
          await seedExam(db, status: AttemptStatus.finished);
        }),
    'profile': Screen((_) => const ProfilePage(), page: true, seed: seedModules),
    // Profile > Reminders with the exact-time reminders + Night Battle switches on (phone refuses exact alarms)
    'reminders': Screen((_) => const RemindersPage(), page: true, seed: (_) async {},
        prefs: {reminderStateKey: jsonEncode(const ReminderState(enabled: true, studyTime: '20:30').toJson())}),
    'exam_list': Screen((_) => const ExamListPage(moduleId: physicsModule), page: true,
        seed: (db) => seedExam(db, status: AttemptStatus.finished)),
    'exam_paper': Screen((_) => const ExamPage(paperId: examPaperId, attemptId: 'a1'), page: true,
        seed: (db) => seedExam(db, status: AttemptStatus.inProgress)),
    'exam_step': Screen((_) => const ExamStepPage(paperId: examPaperId, attemptId: 'a1'), page: true,
        seed: (db) => seedExam(db, status: AttemptStatus.inProgress)),
    'exam_correction': Screen((_) => const ExamPage(paperId: examPaperId, attemptId: 'a1'), page: true,
        seed: (db) => seedExam(db, status: AttemptStatus.finished)),
    // Practice and papers of the V2-only subjects (results on this phone only)
    for (final MapEntry(:key, :value) in <String, (int, Widget)>{
      'v2_entries': (3016, const Scaffold(body: AssessEntries(moduleId: 3016))),
      'v2_practice_list': (3016, const PracticeChapterPage(moduleId: 3016, chapterRef: 'chapter_01', unitNumber: 1)),
      'v2_practice_french': (3009, const PracticeChapterPage(moduleId: 3009, chapterRef: 'chapter_01', unitNumber: 1)),
      'v2_practice_item': (3016, PracticeItemPage(moduleId: 3016, chapterRef: 'chapter_01', practiceId: _v2Practice)),
      'v2_exam_list': (3016, const ExamListPage(moduleId: 3016)),
      'v2_exam_offline': (3016, const ExamListPage(moduleId: 3016)),
      'v2_exam_paper': (3016, ExamPage(paperId: _v2Paper, attemptId: 'open')),
      'v2_exam_step': (3016, ExamStepPage(paperId: _v2Paper, attemptId: 'open')),
      'v2_exam_correction': (3016, ExamPage(paperId: _v2Paper, attemptId: 'done')),
      'v2_exam_correction_dark': (3016, ExamPage(paperId: _v2Paper, attemptId: 'done')),
    }.entries)
      key: Screen((_) => value.$2, page: true, wait: 8, dark: key.endsWith('_dark'),
          v2: () => _v2Server(value.$1)..down = key == 'v2_exam_offline',
          seed: (db) => _seedV2(db, value.$1, papers: key.startsWith('v2_exam') && key != 'v2_exam_offline')),
    // Night Battle (switch p2_night_battle): Home card, lobby, live game, results, report, replay
    for (final e in nbScreens.entries)
      e.key: Screen(e.value.$1, page: e.value.$2, wait: e.value.$3),
  };

  final problems = <String>[];
  final cut = <String>{};
  final tap = <String>{};

  Future<void> pumpScreen(WidgetTester t, String name, Screen sc, String lang, double scale) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(sc.prefs);
    final p = await SharedPreferences.getInstance();
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    addTearDown(db.close);
    final seed = sc.seed;
    final old = seed != null;
    if (old) await seed(db);
    final outbox = _Outbox();
    final body = sc.page ? sc.build(lang) : FhemtFrame(child: Scaffold(body: sc.build(lang)));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          bacStreamProvider.overrideWithValue('se'),
          streakProvider.overrideWith(_Streak.new),
          unlockProvider.overrideWith(() => _Stage(name == 'home_stage1' ? 1 : 3)),
          phase2FlagsProvider.overrideWithValue(name == 'reminders'
              ? const Phase2Flags(homeV2: true, channels: true, challenge: true, nightBattle: true,
                  exactReminders: true)
              : const Phase2Flags(homeV2: true, channels: true, challenge: true)),
          reminderNotifierProvider.overrideWithValue(_Phone()),
          nbAlarmsProvider.overrideWithValue(_NoExact()),
          homeFetchProvider.overrideWithValue((u, h) async => throw Exception('offline')),
          coreLoopRepositoryProvider.overrideWithValue(CoreLoopRepository(
            outbox: outbox,
            now: () => DateTime.utc(2026, 12, 15, 17),
            fetch: (_) async => starterBytes,
          )),
          channelsRepositoryProvider.overrideWithValue(ChannelsRepository(
            prefs: p,
            now: () => DateTime.parse('2026-12-14T22:00:00+01:00'),
            token: () => 'tok',
            http: (method, url, headers, [b]) async => http.Response.bytes(
              utf8.encode(url.path.endsWith('index.json')
                  ? indexText
                  : url.path.endsWith('feed.json')
                  ? feedText
                  : counts),
              200,
            ),
          )),
          if (old) ...[
            appDatabaseProvider.overrideWithValue(db),
            if (sc.v2 case final v2?)
              contentV2StudyProvider.overrideWithValue(ContentV2Study(db, BundleImporter(db), v2().call)),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            isSignedInProvider.overrideWithValue(true),
            isGuestProvider.overrideWithValue(false),
            catalogValueProvider.overrideWithValue(null),
            isBacProvider.overrideWithValue(true),
            serverStatsProvider.overrideWith(_Stats.new),
          ],
          challengeRepositoryProvider.overrideWithValue(ChallengeRepository(
            db: db,
            quiz: QuizRepository(db, OutboxRepository(db), ProgressRepository(db, OutboxRepository(db))),
            prefs: p,
            token: () => 'tok',
            send: (m, u, h, [b]) async => http.Response.bytes(utf8.encode(jsonEncode(sc.challenge)), 200),
          )),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: sc.dark ? AppTheme.dark : old ? AppTheme.light : null,
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: body,
        ),
      ),
    );
    for (var i = 0; i < sc.wait; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  for (final lang in ['ar', 'fr', 'en']) {
    for (final entry in screens.entries) {
      testWidgets('responsive ${entry.key} $lang', (t) async {
        addTearDown(t.view.reset);
        // which widget broke (file:line), listed under the error's first line
        final culprits = <String>[];
        final onError = FlutterError.onError;
        FlutterError.onError = (d) {
          final culprit = d.informationCollector
              ?.call()
              .whereType<DiagnosticsProperty<Object>>()
              .where((p) => p is DiagnosticsDebugCreator || '${p.name}'.contains('error-causing widget'))
              .map((p) => '${p.value}'.replaceAll('\n', ' '))
              .map((v) => v.length > 300 ? v.substring(0, 300) : v)
              .firstOrNull;
          final first = d.exceptionAsString().split('\n').first;
          culprits.add(culprit == null ? first : '$first @ $culprit');
          onError?.call(d);
        };
        try {
          for (final size in sizes.entries) {
            for (final scale in scales) {
              t.view.physicalSize = size.value * 2;
              t.view.devicePixelRatio = 2;
              final where = '${entry.key} $lang ${size.key} x$scale';
              await pumpScreen(t, entry.key, entry.value, lang, scale);
              if (entry.value.v2 != null) {
                expect(find.byType(LoadingView), findsNothing, reason: 'the real screen, not the spinner');
              }
              for (var e = t.takeException(); e != null; e = t.takeException()) {
                problems.add('$where: ${'$e'.split('\n').first}');
              }
              for (final w in culprits.toSet()) {
                problems.add('$where:   $w');
              }
              culprits.clear();
              // text cut with "..." (only what is on screen)
              for (final r in t.renderObjectList<RenderParagraph>(find.byType(RichText))) {
                if (r.attached && r.didExceedMaxLines && r.hasSize) {
                  final text = r.text.toPlainText().replaceAll('\n', ' ');
                  final key = '${entry.key} $lang: "${text.length > 40 ? '${text.substring(0, 40)}…' : text}"';
                  if (!cut.any((c) => c.startsWith(key))) cut.add('$key (first at ${size.key} x$scale)');
                }
              }
              if (size.key == 'small' && scale == 1.0) {
                final h = t.ensureSemantics();
                final ev = await androidTapTargetGuideline.evaluate(t);
                if (!ev.passed) {
                  for (final line in ev.reason!.split('\n').where((l) => l.trim().isNotEmpty)) {
                    tap.add('${entry.key} $lang: ${line.trim()}');
                  }
                }
                h.dispose();
              }
              if (autoUpdateGoldenFiles && lang != 'en' && pictureSizes.contains(size.key) &&
                  pictureScales.contains(scale)) {
                await expectLater(
                  find.byType(MaterialApp),
                  matchesGoldenFile('../docs/claude/screens/resp_${entry.key}_${size.key}_x${scale}_$lang.png'),
                );
              }
              await t.pumpWidget(const SizedBox()); // stop timers
              await t.pump(const Duration(seconds: 3));
              t.takeException();
            }
          }
        } finally {
          FlutterError.onError = onError;
        }
      });
    }
  }

  tearDownAll(() {
    String part(String title, Iterable<String> xs) =>
        xs.isEmpty ? '$title: none' : '$title (${xs.length}):\n  ${xs.join('\n  ')}';
    // ignore: avoid_print
    print('RESPONSIVE REPORT\n${part('OVERFLOW', problems)}\n${part('CUT', cut)}\n${part('TAP', tap)}');
  });

  test('no overflow on any screen', () => expect(problems, isEmpty));
}
