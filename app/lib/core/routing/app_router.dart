import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/login_signup_screens.dart';
import '../../features/auth/presentation/password_screens.dart';
import '../../features/auth/presentation/start_screens.dart';
import '../../features/cv/presentation/cv_editor_screen.dart';
import '../../features/cv/presentation/cv_list_screen.dart';
import '../../features/cv/presentation/cv_preview_screen.dart';
import '../../features/cv/presentation/history_screen.dart';
import '../../features/cv/presentation/tailor_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/home/presentation/shell.dart';
import '../../features/lesson/presentation/lesson_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/interview/presentation/interview_list_screen.dart';
import '../../features/interview/presentation/plan_form_screen.dart';
import '../../features/interview/presentation/plan_screen.dart';
import '../../features/interview/presentation/practice_screen.dart';
import '../../features/interview/presentation/voice_interview_screen.dart';
import '../../features/quiz/presentation/quiz_screen.dart';
import '../../features/quiz/presentation/result_screen.dart';
import '../../features/tracks/presentation/track_screen.dart';
import '../../features/tracks/presentation/tracks_screen.dart';
import '../../features/tutor/presentation/tutor_screen.dart';
import '../../features/legal/legal_screen.dart';
import '../../features/profile/domain/profile.dart';
import '../../features/profile/presentation/edit_screens.dart';
import '../../features/profile/presentation/notification_settings_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import 'routes.dart';

/// Where the visitor must go instead of [path], or null to stay.
String? authRedirect(AuthState auth, String path) {
  // anyone may read the Terms and Privacy pages
  if (path.startsWith('/legal/')) return null;
  switch (auth) {
    case AuthStarting() || AuthUnreachable():
      return path == Routes.splash ? null : Routes.splash;
    case AuthSignedOut():
      return Routes.guest.contains(path) ? null : Routes.welcome;
    case AuthSignedIn(:final account):
      // as on the website, onboarding comes first
      if (!account.onboardingDone) return path == Routes.onboarding ? null : Routes.onboarding;
      final leave = path == Routes.splash || path == Routes.onboarding || Routes.guest.contains(path);
      return leave ? Routes.home : null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final changed = ValueNotifier(0);
  // only logging in or out, or finishing onboarding, moves the visitor (not a renamed account)
  ref.listen(
    authControllerProvider.select((s) => (s.runtimeType, s is AuthSignedIn && s.account.onboardingDone)),
    (_, _) => changed.value++,
  );
  ref.onDispose(changed.dispose);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: changed,
    redirect: (context, state) {
      final path = state.uri.path;
      final auth = ref.read(authControllerProvider);
      // a new password can only be set right after a recovery code
      if (path == Routes.reset && auth is AuthSignedOut && ref.read(codeFlowProvider)?.recoveryToken == null) {
        return Routes.welcome;
      }
      return authRedirect(auth, path);
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(path: Routes.signup, builder: (_, _) => const SignupScreen()),
      GoRoute(path: Routes.forgot, builder: (_, _) => const ForgotScreen()),
      GoRoute(path: Routes.code, builder: (_, _) => const CodeScreen()),
      GoRoute(path: Routes.reset, builder: (_, _) => const ResetScreen()),
      GoRoute(path: Routes.changePassword, builder: (_, _) => const ChangePasswordScreen()),
      GoRoute(
        path: Routes.editProfile,
        redirect: (_, state) => state.extra is Profile ? null : Routes.profile,
        builder: (_, state) => EditProfileScreen(profile: state.extra! as Profile),
      ),
      GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: '/lessons/:id', builder: (_, s) => LessonScreen(key: ValueKey(s.pathParameters['id']), id: s.pathParameters['id']!)),
      GoRoute(path: '/lessons/:id/tutor', builder: (_, s) => TutorScreen(lessonId: s.pathParameters['id']!)),
      GoRoute(path: '/quizzes/:id', builder: (_, s) => QuizScreen(key: ValueKey(s.pathParameters['id']), id: s.pathParameters['id']!)),
      GoRoute(path: '/quizzes/:id/result', builder: (_, s) => ResultScreen(quizId: s.pathParameters['id']!)),
      GoRoute(path: Routes.cvHistory, builder: (_, _) => const TailorHistoryScreen()),
      GoRoute(path: '/cv/:id', builder: (_, s) => CvEditorScreen(key: ValueKey(s.pathParameters['id']), id: s.pathParameters['id']!)),
      GoRoute(path: '/cv/:id/preview', builder: (_, s) => CvPreviewScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/cv/:id/tailor', builder: (_, s) => TailorScreen(id: s.pathParameters['id']!)),
      GoRoute(path: Routes.interviewNew, builder: (_, _) => const PlanFormScreen()),
      GoRoute(path: '/interview/plans/:id', builder: (_, s) => PlanScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/interview/plans/:id/edit', builder: (_, s) => PlanFormScreen(planId: s.pathParameters['id']!)),
      GoRoute(
        path: '/interview/plans/:id/top',
        builder: (_, s) => PracticeScreen(planId: s.pathParameters['id']!, speak: s.uri.queryParameters['mode'] == 'speak'),
      ),
      GoRoute(
        path: '/interview/plans/:id/voice',
        builder: (_, s) => VoiceInterviewScreen(planId: s.pathParameters['id']!, sessionId: s.uri.queryParameters['session']),
      ),
      GoRoute(path: '/interview/sessions/:id', builder: (_, s) => PracticeScreen(sessionId: s.pathParameters['id']!)),
      GoRoute(path: Routes.notifications, builder: (_, _) => const NotificationSettingsScreen()),
      GoRoute(path: '/legal/:slug', builder: (_, s) => LegalScreen(slug: s.pathParameters['slug']!)),
      // outside the shell, so Home can open a track on top of itself
      GoRoute(path: '/tracks/:slug', builder: (_, s) => TrackScreen(slug: s.pathParameters['slug']!)),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: Routes.tracks, builder: (_, _) => const TracksScreen())]),
          // Career: the CV builder and interview prep share one tab, switched at the top
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.cv, builder: (_, _) => const CvListScreen()),
            GoRoute(path: Routes.interview, builder: (_, _) => const InterviewListScreen()),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: Routes.profile, builder: (_, _) => const ProfileScreen())]),
        ],
      ),
    ],
  );
});
