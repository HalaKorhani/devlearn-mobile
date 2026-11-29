// The server sends to registration tokens (FCM v1 "token"), the same as for the website. The replacement for these
// calls registers a different kind of id, so the token calls stay until the sender changes too.
// ignore_for_file: deprecated_member_use
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_service.dart';

const _channel = AndroidNotificationDetails(
  'devlearn',
  'Reminders and updates',
  channelDescription: 'Study reminders, unlocked topics and daily tips',
  importance: Importance.high,
  priority: Priority.high,
  color: Color(0xFF832161),
);

const _settings = InitializationSettings(android: AndroidInitializationSettings('ic_notification'));

/// The website's sender sends data-only messages (title, body, url), so the app draws the notification itself.
/// A message that already carries a notification (a test from the Firebase console) is shown by the system.
Future<void> _show(FlutterLocalNotificationsPlugin plugin, RemoteMessage message) async {
  final data = message.data;
  final title = data['title'] as String? ?? message.notification?.title;
  if (title == null) return;
  final body = data['body'] as String? ?? message.notification?.body ?? '';
  await plugin.show(
    // the same tag replaces the earlier notification instead of stacking
    id: (data['tag'] as String? ?? message.messageId ?? title).hashCode & 0x7fffffff,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(android: _channel),
    payload: data['url'] as String? ?? '/home',
  );
}

@pragma('vm:entry-point')
Future<void> _inBackground(RemoteMessage message) async {
  if (message.notification != null) return;
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(settings: _settings);
  await _show(plugin, message);
}

class FirebasePush extends PushService {
  final _local = FlutterLocalNotificationsPlugin();

  /// Null when Firebase cannot start (no google-services.json, no Google Play services): the app works without it.
  static Future<FirebasePush?> create() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_inBackground);
      return FirebasePush();
    } catch (e) {
      debugPrint('Push notifications are off: $e');
      return null;
    }
  }

  @override
  Future<void> start(void Function(String path) onOpen) async {
    await _local.initialize(
      settings: _settings,
      onDidReceiveNotificationResponse: (response) => onOpen(response.payload ?? '/home'),
    );
    // the app was closed and a notification opened it
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) onOpen(launch!.notificationResponse?.payload ?? '/home');
    final first = await FirebaseMessaging.instance.getInitialMessage();
    if (first != null) onOpen(first.data['url'] as String? ?? '/home');
    FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen(m.data['url'] as String? ?? '/home'));
    FirebaseMessaging.onMessage.listen((m) => _show(_local, m));
  }

  @override
  Future<String?> enable() async {
    final permission = await FirebaseMessaging.instance.requestPermission();
    if (permission.authorizationStatus == AuthorizationStatus.denied) return null;
    return FirebaseMessaging.instance.getToken();
  }

  @override
  Future<bool> allowed() async {
    final status = (await FirebaseMessaging.instance.getNotificationSettings()).authorizationStatus;
    return status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional;
  }

  @override
  Stream<String> get tokenChanges => FirebaseMessaging.instance.onTokenRefresh;

  @override
  Future<void> forget() => FirebaseMessaging.instance.deleteToken();
}
