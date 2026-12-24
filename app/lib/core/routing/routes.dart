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
  static String tutor(String lessonId) => '/lessons/$lessonId/tutor';
  static String quiz(String id) => '/quizzes/$id';
  static String quizResult(String id) => '/quizzes/$id/result';
  static const cv = '/cv';
  static const cvHistory = '/cv-history';
  static String cvEdit(String id) => '/cv/$id';
  static String cvPreview(String id) => '/cv/$id/preview';
  static String cvTailor(String id) => '/cv/$id/tailor';
  static const interview = '/interview';
  static const interviewNew = '/interview/new';
  static String interviewPlan(String id) => '/interview/plans/$id';
  static String interviewEdit(String id) => '/interview/plans/$id/edit';
  static String interviewTop(String id, {bool speak = false}) => '/interview/plans/$id/top${speak ? '?mode=speak' : ''}';
  static String interviewVoice(String planId, {String? sessionId}) =>
      '/interview/plans/$planId/voice${sessionId == null ? '' : '?session=$sessionId'}';
  static String interviewSession(String id) => '/interview/sessions/$id';
  static String legal(String slug) => '/legal/$slug';
  static const profile = '/profile';
  static const notifications = '/profile/notifications';
  static const editProfile = '/profile/edit';
  static const changePassword = '/profile/password';

  /// Screens a logged-out visitor may see.
  static const guest = {welcome, login, signup, forgot, code, reset};
}
