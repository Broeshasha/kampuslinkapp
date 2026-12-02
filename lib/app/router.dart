import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/analytics/analytics.dart';

import '../data/catalog/catalog.dart';
import '../features/assess/exam_pages.dart';
import '../features/assess/practice_pages.dart';
import '../features/cases/case_page.dart';
import '../features/chat/chat_page.dart';
import '../features/home/home_page.dart';
import '../features/lesson/lesson_reader_page.dart';
import '../features/modules/module_page.dart';
import '../features/modules/modules_page.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/preview/preview_page.dart';
import '../features/onboarding/onboarding_status.dart';
import '../features/profile/profile_page.dart';
import '../features/quiz/quiz_page.dart';
import '../features/shop/shop_page.dart';
import '../features/reminders/reminders_page.dart';
import '../features/reminders/review_session_page.dart';
import '../features/profile/download_doctor_page.dart';
import '../features/profile/renderer_preview_page.dart';
import '../features/profile/downloads_page.dart';
import '../features/profile/math_audit_page.dart';
import '../features/profile/saved_cards_page.dart';
import '../features/profile/states_demo_page.dart';
import '../features/profile/study_profile_page.dart';
import '../ui/fhemt/gallery/design_gallery_page.dart';
import '../core/config/phase2_flags.dart';
import '../data/push/push_registration.dart' show pendingPushRoute;
import '../features/channels/channels_pages.dart';
import '../features/daily5/daily5_page.dart';
import '../features/daily5/fhemt_home_page.dart';
import '../features/daily5/question_page.dart';
import 'app_shell.dart';
import 'splash_page.dart';

int _id(GoRouterState state, String name) =>
    int.tryParse(state.pathParameters[name] ?? '') ?? 0;

/// 3 tab branches + onboarding gate. The gate only ever sends you INTO
/// onboarding (or splash while checking); onboarding leaves by itself.
final routerProvider = Provider<GoRouter>((ref) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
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
      if (location == '/onboarding' || location == '/doctor') return null;
      return switch (ref.read(onboardingStatusProvider)) {
        OnboardingStatus.loading => location == '/splash' ? null : '/splash',
        OnboardingStatus.needed => '/onboarding',
        OnboardingStatus.done => location == '/splash' ? '/home' : null,
      };
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingPage()),
      GoRoute(path: '/doctor', builder: (_, _) => const DownloadDoctorPage()),
      GoRoute(path: '/review', builder: (_, _) => const ReviewSessionPage()),
      GoRoute(path: '/shop', builder: (_, _) => const ShopPage()),
      // Phase 2 design gallery: reachable only from a debug-build button.
      if (kDebugMode)
        GoRoute(
          path: '/design',
          builder: (context, _) =>
              DesignGalleryPage(onClose: () => context.go('/profile')),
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
      GoRoute(path: '/daily5', builder: (_, _) => const Daily5Page()),
      // in-app channels (switch p2_channels; reached from the new Home)
      GoRoute(path: '/channels', builder: (_, _) => const ChannelsPage()),
      GoRoute(
        path: '/channels/:id',
        builder: (_, state) =>
            ChannelFeedPage(channelId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/question/:id',
        builder: (_, state) => QuestionPage(
          questionId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                // p2_home_v2 (founder-only until launch): the new Home
                builder: (_, _) => Consumer(
                  builder: (_, ref, _) => ref.watch(phase2FlagsProvider).homeV2
                      ? const FhemtHomePage()
                      : const HomePage(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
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
                        // B16: no chat on the bac track (minors).
                        redirect: (_, state) => ref.read(isBacProvider)
                            ? '/modules/${state.pathParameters['moduleId']}'
                            : null,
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
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (_, _) => const ProfilePage(),
                routes: [
                  // Debug-only page (the button exists only in debug runs).
                  GoRoute(
                    path: 'saved',
                    builder: (_, _) => const SavedCardsPage(),
                  ),
                  GoRoute(
                    path: 'downloads',
                    builder: (_, _) => const DownloadsPage(),
                  ),
                  GoRoute(
                    path: 'reminders',
                    builder: (_, _) => const RemindersPage(),
                  ),
                  GoRoute(
                    path: 'studies',
                    builder: (_, _) => const StudyProfilePage(),
                  ),
                  GoRoute(
                    path: 'states',
                    builder: (_, _) => const StatesDemoPage(),
                  ),
                  GoRoute(
                    path: 'renderer',
                    builder: (_, _) => const RendererPreviewPage(),
                  ),
                  GoRoute(
                    path: 'math-audit',
                    builder: (_, _) => const MathAuditPage(),
                  ),
                ],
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
    if (name != null) Analytics.screen(name);
  }

  router.routerDelegate.addListener(logScreen);
  // a tapped push (also a cold start: the value may already be there)
  void openPush() {
    final target = pendingPushRoute.value;
    if (target == null) return;
    pendingPushRoute.value = null;
    Future.microtask(() => router.push(target));
  }

  pendingPushRoute.addListener(openPush);
  openPush();
  ref.onDispose(() {
    pendingPushRoute.removeListener(openPush);
    router.dispose();
    refresh.dispose();
  });
  return router;
});
