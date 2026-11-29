import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/push/push_service.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show FakeServer, MemoryTokens, Reply, account, homeData, newSession, ok;

const token = 'device-token-1';

class FakePush extends PushService {
  bool permission = true;
  int forgotten = 0;

  @override
  Future<String?> enable() async => permission ? token : null;
  @override
  Future<bool> allowed() async => permission;
  @override
  Future<void> forget() async => forgotten++;
}

void main() {
  late List<RequestOptions> requests;

  Reply route(RequestOptions r) {
    requests.add(r);
    return switch (r.path) {
      '/auth/refresh' => ok({'session': newSession, 'user': account}),
      '/home' => ok(homeData()),
      '/profile' => ok({
          'profile': {...account, 'timezone': 'Asia/Beirut', 'language': 'en'},
          'learning': null,
        }),
      '/settings/notifications' when r.method == 'GET' => ok([
          {'key': 'daily_tip', 'name': 'Daily tip', 'channels': ['push'], 'sendTime': '09:00', 'enabled': true}
        ]),
      '/cvs' => ok(<Object>[]),
      _ => ok(null),
    };
  }

  Future<ProviderContainer> start(WidgetTester tester, FakePush push) async {
    requests = [];
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    final container = ProviderContainer(overrides: [
      pushServiceProvider.overrideWithValue(push),
      tokenStoreProvider.overrideWithValue(tokens),
      apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: FakeServer(route))),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const DevLearnApp(webFonts: false)));
    await tester.pumpAndSettle();
    return container;
  }

  test('website links open the matching screen', () {
    expect(pushRoute('/home'), '/home');
    expect(pushRoute('/lessons/abc'), '/lessons/abc');
    expect(pushRoute('/quizzes/q1/result'), '/quizzes/q1/result');
    expect(pushRoute('/tracks/flutter'), '/tracks/flutter');
    expect(pushRoute('/interview/session/s1'), '/interview/sessions/s1');
    expect(pushRoute('/interview/p1'), '/interview/plans/p1');
    expect(pushRoute('/something-new'), '/home');
  });

  testWidgets('logging in registers the phone and logging out removes it first', (tester) async {
    final push = FakePush();
    await start(tester, push);
    final registered = requests.firstWhere((r) => r.path == '/devices/register');
    expect(registered.data, {'token': token, 'platform': 'android'});

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();

    final paths = requests.map((r) => '${r.method} ${r.path}').toList();
    expect(paths.indexOf('DELETE /devices'), greaterThan(-1));
    expect(paths.indexOf('DELETE /devices'), lessThan(paths.indexOf('POST /auth/logout')));
    expect(push.forgotten, 1);
  });

  testWidgets('a tapped notification opens its screen', (tester) async {
    final container = await start(tester, FakePush());
    container.read(tappedNotificationProvider.notifier).state = '/cv';
    await tester.pumpAndSettle();
    expect(find.text('CV builder'), findsOneWidget);
    expect(container.read(tappedNotificationProvider), isNull);
  });

  testWidgets('choices are saved, and a phone without permission says so', (tester) async {
    final push = FakePush()..permission = false;
    await start(tester, push);
    expect(requests.where((r) => r.path == '/devices/register'), isEmpty);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Off for this phone'), findsOneWidget);

    await tester.tap(find.text('Daily tip'));
    await tester.pumpAndSettle();
    final saved = requests.lastWhere((r) => r.path == '/settings/notifications' && r.method == 'PUT');
    expect(saved.data, {'key': 'daily_tip', 'enabled': false});

    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not turned on'), findsOneWidget);
  });
}
