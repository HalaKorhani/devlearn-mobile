import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/login_signup_screens.dart';
import '../../features/auth/presentation/password_screens.dart';
import '../../features/auth/presentation/start_screens.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/profile/domain/profile.dart';
import '../../features/profile/presentation/edit_screens.dart';
import '../../features/profile/presentation/profile_screen.dart';
import 'routes.dart';

/// Where the visitor must go instead of [path], or null to stay.
String? authRedirect(AuthState auth, String path) {
  switch (auth) {
    case AuthStarting() || AuthUnreachable():
      return path == Routes.splash ? null : Routes.splash;
    case AuthSignedOut():
      return Routes.guest.contains(path) ? null : Routes.welcome;
    case AuthSignedIn():
      return path == Routes.splash || Routes.guest.contains(path) ? Routes.home : null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final changed = ValueNotifier(0);
  // only a change of kind (logged in, logged out...) moves the visitor, not a renamed account
  ref.listen(authControllerProvider.select((s) => s.runtimeType), (_, _) => changed.value++);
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
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: Routes.profile, builder: (_, _) => const ProfileScreen())]),
        ],
      ),
    ],
  );
});
