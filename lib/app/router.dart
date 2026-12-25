import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/analytics/analytics.dart';
import '../core/errors/crash_context.dart';

import '../data/catalog/catalog.dart';
import '../features/assess/exam_pages.dart';
import '../features/assess/practice_pages.dart';
import '../features/cases/case_page.dart';
import '../features/chat/chat_page.dart';
import '../features/content_v2/content_v2_preview_page.dart';
import '../features/home/home_page.dart';
import '../features/lesson/lesson_reader_page.dart';
import '../features/modules/module_page.dart';
import '../features/modules/modules_page.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/preview/preview_page.dart';
import '../features/onboarding/onboarding_status.dart';
import '../features/profile/profile_page.dart';
import '../features/quiz/quiz_page.dart';
import '../features/reminders/reminders_page.dart';
import '../features/reminders/review_session_page.dart';
import '../features/profile/download_doctor_page.dart';
import '../features/profile/founder_diag_page.dart';
import '../features/notif_v2/founder_notifs_page.dart';
import '../features/brain/founder_brain_page.dart';
import '../features/profile/renderer_preview_page.dart';
import '../features/profile/downloads_page.dart';
import '../features/profile/math_audit_page.dart';
import '../features/profile/saved_cards_page.dart';
import '../features/profile/states_demo_page.dart';
import '../features/home/study_activity.dart';
import '../features/reels/reels_page.dart';
import '../features/play/play_page.dart';
import '../features/video/video_pages.dart';
import '../features/video/video_settings.dart' show FounderVideosPage;
import '../data/reels/reels_source.dart' show ReelScope;
import '../ui/fhemt/gallery/design_gallery_page.dart';
import '../core/config/phase2_flags.dart';
import '../data/push/push_registration.dart' show pendingPushRoute;
import '../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../data/notif_v2/notif_push.dart'
    show notifTapRoute, readPendingRoute, clearPendingRoute;
import '../features/notif_v2/notif_settings_page.dart';
import '../features/challenge/challenge_landing.dart';
import '../features/challenge/challenge_pages.dart';
import '../features/channels/channels_pages.dart';
import '../features/daily5/daily5_page.dart';
import '../features/daily5/fhemt_home_page.dart';
import '../features/daily5/question_page.dart';
import '../features/night_battle/nb_game_page.dart';
import '../features/night_battle/nb_lobby_page.dart';
import '../features/night_battle/nb_replay_page.dart';
import '../features/night_battle/nb_report_page.dart';
import '../data/social/notes.dart' show notesOnProvider, notesPublicProvider;
import '../ui/fhemt/tokens.dart' show FSubject;
import '../data/social/desk.dart' show deskOnProvider;
import '../features/social/desk_camera_page.dart';
import '../features/social/desk_viewer_page.dart';
import '../features/social/founder_reports_page.dart';
import '../features/social/note_camera_page.dart' show NoteCameraPage;
import '../features/social/note_check_page.dart';
import '../features/social/notes_feed.dart' show ReelsNotesTab;
import '../features/social/notes_pages.dart';
import '../features/social/buddy_pages.dart';
import '../features/social/post_rules_page.dart';
import 'app_shell.dart';
import 'shell_tabs.dart';
import 'pending_link.dart';
import 'splash_page.dart';

int _id(GoRouterState state, String name) =>
    int.tryParse(state.pathParameters[name] ?? '') ?? 0;

/// Tab branches (AppTab: Home / Study / Play / Reels; the nav bar shows
/// the server's list; the profile is a page above them) + onboarding gate. The gate
/// sends you INTO onboarding (or splash while checking), and OUT of it once it is finished on this device.
final routerProvider = Provider<GoRouter>((ref) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  // one page-depth observer per tab: the nav bar only on a tab's first page
  final shellObservers = ShellObservers();
  final refresh = ValueNotifier<int>(0);
  ref.listen<OnboardingStatus>(
    onboardingStatusProvider,
    (previous, next) => refresh.value++,
  );
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final location = state.matchedLocation;
      // finished onboarding: back (phone or browser) never returns to it
      if (location == '/onboarding') {
        return onboardingFinishedHere(ref)
            ? (takePendingLink() ?? '/home')
            : null;
      }
      if (location == '/doctor') return null;
      // the website: a friend without the app sees the challenge landing page
      if (kIsWeb && (isChallengeLink(location) || isBuddyLink(location))) return null;
      final status = ref.read(onboardingStatusProvider);
      // job 6: a challenge link that arrives before sign-in / onboarding is
      // kept and opened right after it (incoming links always open at once)
      if ((isChallengeLink(location) || isBuddyLink(location)) &&
          status != OnboardingStatus.done) {
        pendingLink.value = location;
      }
      return switch (status) {
        OnboardingStatus.loading => location == '/splash' ? null : '/splash',
        OnboardingStatus.needed => '/onboarding',
        OnboardingStatus.done =>
          (location == '/splash' || location == '/home'
                  ? takePendingLink()
                  : null) ??
              (location == '/splash' ? '/home' : null),
      };
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingPage()),
      GoRoute(path: '/doctor', builder: (_, _) => const DownloadDoctorPage()),
      GoRoute(path: '/diag', builder: (_, _) => const FounderDiagPage()),
      // Notifications V2 founder page: the server decides (notif_admin_whoami)
      GoRoute(
        path: '/founder/notifs',
        builder: (_, _) => const FounderNotifsPage(),
      ),
      // Brain V1 inspector: this phone's brain only (the page checks access)
      GoRoute(
        path: '/founder/brain',
        builder: (_, _) => const FounderBrainPage(),
      ),
      // Videos (phase D): counts of this phone (founder only, the page checks)
      GoRoute(
        path: '/founder/videos',
        builder: (_, _) => const FounderVideosPage(),
      ),
      // Videos: "Practice this" (?m=module&s=skill or &ch=chapter&v=video)
      GoRoute(
        path: '/video/practice',
        builder: (_, state) {
          final q = state.uri.queryParameters;
          return VideoPracticePage(
            moduleId: int.tryParse(q['m'] ?? '') ?? 0,
            skill: q['s'],
            chapter: int.tryParse(q['ch'] ?? ''),
            videoId: q['v'],
          );
        },
      ),
      // Videos: one video full screen (chapter, Home card, "Watch why")
      GoRoute(
        path: '/video/:id',
        builder: (_, state) => VideoSinglePage(
          key: ValueKey('video-page-${state.pathParameters['id']}'),
          videoId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(path: '/review', builder: (_, _) => const ReviewSessionPage()),
      // the XP shop screen was removed (store removed 19 Dec): old links go Home
      GoRoute(path: '/shop', redirect: (_, _) => '/home'),
      // Phase 2 design gallery: reachable only from a debug-build button.
      if (kDebugMode)
        GoRoute(
          path: '/design',
          builder: (context, _) => DesignGalleryPage(
            onClose: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
        ),
      // Content V2 preview (docs/claude/CONTENT_V2_BUILD.md): every build; the server
      // (get_my_content_v2) returns V2 only to testers, everybody else sees an empty page.
      GoRoute(
        path: '/content-v2',
        builder: (_, _) => const ContentV2PreviewPage(),
      ),
      GoRoute(
        path: '/preview/:moduleId',
        builder: (_, state) =>
            PreviewModulePage(moduleId: _id(state, 'moduleId')),
      ),
      GoRoute(
        path: '/case/:setId',
        builder: (_, state) =>
            CasePage(setId: state.pathParameters['setId'] ?? ''),
      ),
      // «تحدي اليوم» (Home card, push taps)
      // (study time counts here too: Profile «Minutes studied»)
      GoRoute(
        path: '/daily5',
        builder: (_, _) => const StudyActivity(child: Daily5Page()),
      ),
      // Night Battle (switch p2_night_battle; Home card)
      GoRoute(path: '/nb', builder: (_, _) => const NbLobbyPage()),
      GoRoute(
        path: '/nb/play/:id',
        builder: (_, state) => StudyActivity(
          child: NbGamePage(gameId: state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/nb/report/:id',
        builder: (_, state) =>
            NbReportPage(gameId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/nb/replay/:id',
        builder: (_, state) =>
            NbReplayPage(gameId: state.pathParameters['id'] ?? ''),
      ),
      // challenge a friend (job 6): https://kampus-link.com/c/<code> opens here
      GoRoute(
        path: '/c/:code',
        builder: (_, state) {
          final code = (state.pathParameters['code'] ?? '').toUpperCase();
          return kIsWeb
              ? ChallengeLandingPage(code: code)
              : ChallengePlayPage(code: code);
        },
      ),
      GoRoute(
        path: '/challenge/new',
        builder: (_, state) => ChallengeCreatePage(
          subject: state.uri.queryParameters['subject'],
          chapter: int.tryParse(state.uri.queryParameters['chapter'] ?? ''),
        ),
      ),
      // Study Buddy (switch social_buddy; off = Home, like before)
      GoRoute(
        path: '/buddies',
        redirect: (_, _) => ref.read(phase2FlagsProvider).socialBuddy ? null : '/home',
        builder: (_, state) => BuddyPage(pair: state.uri.queryParameters['p']),
      ),
      GoRoute(
        path: '/b/:code',
        redirect: (_, _) =>
            kIsWeb || ref.read(phase2FlagsProvider).socialBuddy ? null : '/home',
        builder: (_, state) {
          final code = (state.pathParameters['code'] ?? '').toUpperCase();
          return kIsWeb ? BuddyWebPage(code: code) : BuddyJoinPage(code: code);
        },
      ),
      // Study Notes (switch social_notes; off = Home, like before)
      for (final (path, page) in <(String, Widget Function(GoRouterState))>[
        ('/notes/new', (_) => const PostRulesGate(child: NoteCameraPage())),
        ('/notes/check', (_) => const NoteCheckPage()),
        ('/notes/mine', (_) => const MyNotesPage()),
        (
          '/notes/folder/:subject',
          (s) => NotesFolderPage(
            subject: FSubject.parse(s.pathParameters['subject']),
            user: s.uri.queryParameters['u'],
            filter: switch (s.uri.queryParameters['f']) {
              'public' => 'public',
              'private' => 'private',
              _ => 'all',
            },
          ),
        ),
        (
          '/notes/n/:id',
          (s) => NoteViewPage(
            id: s.pathParameters['id'] ?? '',
            page: (int.tryParse(s.uri.queryParameters['p'] ?? '') ?? 1).clamp(1, 10),
          ),
        ),
        ('/u/:name', (s) => StudentPublicPage(nickname: s.pathParameters['name'] ?? '')),
      ])
        GoRoute(
          path: path,
          // the page of another student only while public notes are open
          redirect: (_, s) => ref.read(path == '/u/:name' || s.uri.queryParameters.containsKey('u') ? notesPublicProvider : notesOnProvider) ? null : '/home',
          builder: (_, state) => page(state),
        ),
      // Study Desk (switch social_desk; off = Home, like before)
      GoRoute(
        path: '/desk/new',
        redirect: (_, _) => ref.read(deskOnProvider) ? null : '/home',
        builder: (_, _) => const PostRulesGate(child: DeskCameraPage()),
      ),
      GoRoute(
        path: '/desk',
        redirect: (_, _) => ref.read(deskOnProvider) ? null : '/home',
        builder: (_, s) => DeskViewerPage(nickname: s.uri.queryParameters['u']),
      ),
      // Eagle Eye > Reports: the server answers the founder account only
      GoRoute(path: '/founder/god/reports', builder: (_, _) => const FounderReportsPage()),
      // in-app channels (switch p2_channels; reached from the new Home)
      GoRoute(path: '/channels', builder: (_, _) => const ChannelsPage()),
      GoRoute(
        path: '/channels/:id',
        builder: (_, state) =>
            ChannelFeedPage(channelId: state.pathParameters['id'] ?? ''),
      ),
      // Reels (Home v2 brief A): a full-screen page, not a tab. No query =
      // today's feed; ?module=ID[&lessons=1,2] = one subject / chapter;
      // &start=N = back at card N (resume bar).
      GoRoute(
        path: '/reels',
        builder: (_, state) {
          final q = state.uri.queryParameters;
          final scope = ReelScope.fromQuery(q);
          return ReelsPage(
            key: ValueKey('reels-${state.uri}'),
            scope: scope,
            start: int.tryParse(q['start'] ?? '') ?? 0,
          );
        },
      ),
      GoRoute(
        path: '/question/:id',
        builder: (_, state) => QuestionPage(
          questionId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      // Nav V2 (founder 16 Dec): no Me tab. The profile (everything Me had:
      // settings, notifications, founder rows) is a page above the tabs,
      // opened by the round avatar at the top of each tab
      // (lib/features/profile/profile_button.dart). Old links (/profile,
      // /profile/notifications from a push, /profile/settings...) still
      // open it; Back returns to the tab.
      // a short link some messages / old notes used for the Me tab
      GoRoute(path: '/me', redirect: (_, _) => '/profile'),
      GoRoute(
        path: '/profile',
        builder: (_, _) => const ProfilePage(),
        routes: [
          // Me -> Settings: every old Profile function
          GoRoute(path: 'settings', builder: (_, _) => const MeSettingsPage()),
          // Debug-only page (the button exists only in debug runs).
          GoRoute(path: 'saved', builder: (_, _) => const SavedCardsPage()),
          GoRoute(path: 'downloads', builder: (_, _) => const DownloadsPage()),
          // Notifications V2: the old local reminder settings are
          // hidden in this build (old links land on the new screen)
          GoRoute(
            path: 'reminders',
            redirect: (_, _) =>
                ref.read(notifV2Provider) ? '/profile/notifications' : null,
            builder: (_, _) => const RemindersPage(),
          ),
          GoRoute(
            path: 'notifications',
            builder: (_, _) => const NotifSettingsPage(),
          ),
          // University = FROZEN (founder, Dec 2026): no speciality
          // change any more; old links land on Settings (read-only
          // "My studies" there).
          GoRoute(path: 'studies', redirect: (_, _) => '/profile/settings'),
          GoRoute(path: 'states', builder: (_, _) => const StatesDemoPage()),
          GoRoute(
            path: 'renderer',
            builder: (_, _) => const RendererPreviewPage(),
          ),
          GoRoute(path: 'math-audit', builder: (_, _) => const MathAuditPage()),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AppShell(navigationShell: shell, observers: shellObservers),
        // branch order = AppTab order (shell_tabs.dart); the nav bar shows
        // the server's list of them (nav_tabs)
        branches: [
          StatefulShellBranch(
            observers: [shellObservers.tabs[AppTab.home.branch]],
            routes: [
              GoRoute(
                path: '/home',
                // p2_home_v2 (true for everyone since SQL 117, 4 Dec): the new Home
                builder: (_, _) => Consumer(
                  builder: (_, ref, _) => ref.watch(phase2FlagsProvider).homeV2
                      ? const FhemtHomePage()
                      : const HomePage(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            observers: [shellObservers.tabs[AppTab.study.branch]],
            routes: [
              GoRoute(
                path: '/modules',
                builder: (_, _) => const ModulesPage(),
                routes: [
                  GoRoute(
                    path: ':moduleId',
                    builder: (_, state) =>
                        ModulePage(moduleId: _id(state, 'moduleId')),
                    routes: [
                      GoRoute(
                        path: 'practice',
                        parentNavigatorKey: rootKey,
                        builder: (_, state) => PracticeChaptersPage(
                          moduleId: _id(state, 'moduleId'),
                        ),
                      ),
                      GoRoute(
                        path: 'exams',
                        parentNavigatorKey: rootKey,
                        builder: (_, state) =>
                            ExamListPage(moduleId: _id(state, 'moduleId')),
                      ),
                      GoRoute(
                        path: 'chat',
                        parentNavigatorKey: rootKey,
                        // B16: no chat on the bac track (minors). Only a
                        // known non-bac (university, frozen) student keeps
                        // chat; unknown (profile not loaded yet) = no chat.
                        redirect: (_, state) => ref.read(chatAllowedProvider)
                            ? null
                            : '/modules/${state.pathParameters['moduleId']}',
                        builder: (_, state) =>
                            ChatPage(moduleId: _id(state, 'moduleId')),
                      ),
                      // Full screen (above the tab bar) for reading.
                      GoRoute(
                        path: 'lesson/:lessonId',
                        parentNavigatorKey: rootKey,
                        builder: (_, state) => LessonReaderPage(
                          key: ValueKey<String>(
                            state.pathParameters['lessonId'] ?? '',
                          ),
                          moduleId: _id(state, 'moduleId'),
                          lessonId: _id(state, 'lessonId'),
                        ),
                        routes: [
                          GoRoute(
                            path: 'quiz',
                            parentNavigatorKey: rootKey,
                            builder: (_, state) => QuizPage(
                              moduleId: _id(state, 'moduleId'),
                              lessonId: _id(state, 'lessonId'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          // Play (Home v2 brief A): worlds, quick bot match, Night Battle,
          // challenge a friend, league
          StatefulShellBranch(
            observers: [shellObservers.tabs[AppTab.play.branch]],
            routes: [
              GoRoute(path: '/play', builder: (_, _) => const PlayPage()),
            ],
          ),
          // Nav V2 (founder 16 Dec): the Reels tab (today's feed, the same
          // swipe cards as /reels, no close button; checkpoint every 30)
          StatefulShellBranch(
            observers: [shellObservers.tabs[AppTab.reels.branch]],
            routes: [
              GoRoute(
                path: '/reels-tab',
                // Videos (phase D): the student's videos when the switch is
                // on and their stream has a catalog; else the cards as before
                // + «Reels | Notes» above it when social_notes is on
                builder: (_, _) => const ReelsNotesTab(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  // Founder analytics: one screen view per screen change (codes only).
  void logScreen() {
    final path = router.routerDelegate.currentConfiguration.uri.path;
    final name = Analytics.screenFor(path);
    CrashContext.setScreen(
      name ?? 'splash',
    ); // crash reports: where it happened
    if (name != null) Analytics.screen(name);
  }

  router.routerDelegate.addListener(logScreen);
  // a tapped push (also a cold start: the value may already be there).
  // Notifications V2: before sign-in / onboarding is done (or while the
  // account is still loading) the target waits as the pending link and
  // opens right after; it is also in the prefs (a cold start that dies
  // first opens it next time, offline too).
  final prefs = ref.read(sharedPrefsProvider);
  onPendingLinkTaken = (_) => clearPendingRoute(prefs);
  void openPush() {
    final target = notifTapRoute.value ?? pendingPushRoute.value;
    if (target == null) return;
    notifTapRoute.value = null;
    pendingPushRoute.value = null;
    if (ref.read(onboardingStatusProvider) != OnboardingStatus.done) {
      pendingLink.value = target;
      return;
    }
    clearPendingRoute(prefs);
    Future.microtask(() => router.push(target));
  }

  pendingPushRoute.addListener(openPush);
  notifTapRoute.addListener(openPush);
  final stored = readPendingRoute(prefs, DateTime.now());
  if (stored != null && notifTapRoute.value == null) {
    notifTapRoute.value = stored;
  }
  openPush();
  // a challenge link known after Home is shown (install referrer): open it
  void openLink() {
    if (ref.read(onboardingStatusProvider) != OnboardingStatus.done) return;
    final target = takePendingLink();
    if (target != null) Future.microtask(() => router.push(target));
  }

  pendingLink.addListener(openLink);
  ref.onDispose(() {
    pendingPushRoute.removeListener(openPush);
    notifTapRoute.removeListener(openPush);
    onPendingLinkTaken = null;
    pendingLink.removeListener(openLink);
    router.dispose();
    refresh.dispose();
  });
  return router;
});
