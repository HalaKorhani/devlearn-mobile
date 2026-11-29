import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Push notifications as the rest of the app sees them. This default does nothing (tests, or a build without Firebase).
class PushService {
  const PushService();

  /// [onOpen] gets the website path of a tapped notification.
  Future<void> start(void Function(String path) onOpen) async {}

  /// Asks permission and answers this phone's token, or null when notifications are not possible.
  Future<String?> enable() async => null;

  /// Whether the phone currently lets the app show notifications.
  Future<bool> allowed() async => false;

  Stream<String> get tokenChanges => const Stream.empty();

  /// The token stops working; the next [enable] makes a new one.
  Future<void> forget() async {}
}

final pushServiceProvider = Provider<PushService>((ref) => const PushService());

/// A tapped notification waiting to be opened (it may arrive before anyone is logged in).
final tappedNotificationProvider = StateProvider<String?>((ref) => null);

/// The app screen for a website path sent with a notification.
String pushRoute(String path) {
  final parts = Uri.tryParse(path)?.pathSegments ?? const <String>[];
  if (parts.isEmpty) return '/home';
  switch (parts.first) {
    case 'lessons' || 'quizzes':
      return parts.length > 1 ? '/${parts.join('/')}' : '/home';
    case 'tracks':
      return parts.length > 1 ? '/tracks/${parts[1]}' : '/tracks';
    case 'interview':
      if (parts.length > 2 && parts[1] == 'session') return '/interview/sessions/${parts[2]}';
      if (parts.length > 1 && parts[1] != 'new') return '/interview/plans/${parts[1]}';
      return '/interview';
    case 'cv':
      return '/cv';
    case 'profile' || 'settings':
      return '/profile';
    default:
      return '/home';
  }
}
