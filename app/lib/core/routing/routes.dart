abstract class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const login = '/login';
  static const signup = '/signup';
  static const forgot = '/forgot';
  static const code = '/code';
  static const reset = '/reset';
  static const home = '/home';
  static const onboarding = '/onboarding';
  static const tracks = '/tracks';
  static String track(String slug) => '/tracks/${Uri.encodeComponent(slug)}';
  static String lesson(String id) => '/lessons/$id';
  static const profile = '/profile';
  static const editProfile = '/profile/edit';
  static const changePassword = '/profile/password';

  /// Screens a logged-out visitor may see.
  static const guest = {welcome, login, signup, forgot, code, reset};
}
