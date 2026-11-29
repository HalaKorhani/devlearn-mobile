/// Values set at build time with --dart-define.
class AppConfig {
  /// Where the DevLearn API is. The default reaches your computer from the Android emulator;
  /// an iOS simulator needs http://localhost:4000/api/v1, and release builds an https address.
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:4000/api/v1',
  );
}
