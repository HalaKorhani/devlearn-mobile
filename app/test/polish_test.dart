import 'dart:async';

import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/storage/response_cache.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/features/legal/legal_screen.dart';
import 'package:devlearn/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show FakeServer, MemoryTokens, account, homeData, newSession, ok;

class MemoryCache implements ResponseCache {
  final entries = <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>?> read(String key) async => entries[key];
  @override
  Future<void> write(String key, Map<String, dynamic> value) async => entries[key] = value;
  @override
  Future<void> clear() async => entries.clear();
}

void main() {
  test('only things that are read are kept for offline use', () {
    for (final path in ['/home', '/lessons/abc', '/topics/t1', '/technologies/flutter', '/technologies?page=1', '/interview/plans/p1']) {
      expect(isCacheable(path), isTrue, reason: path);
    }
    for (final path in ['/lessons/abc/tutor', '/quizzes/q1', '/cvs/c1', '/auth/me', '/settings/notifications', '/interview/sessions/s1']) {
      expect(isCacheable(path), isFalse, reason: path);
    }
  });

  Future<void> start(WidgetTester tester, FakeServer server, MemoryCache cache) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    await tester.pumpWidget(ProviderScope(
      // a new key, so each start is a fresh app
      key: UniqueKey(),
      overrides: [
        responseCacheProvider.overrideWithValue(cache),
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server, cache: cache)),
      ],
      child: const DevLearnApp(webFonts: false),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('without a connection the last content is shown with a banner, and logout forgets it', (tester) async {
    final cache = MemoryCache();
    var online = true;
    final server = FakeServer((r) => !online
        ? null
        : r.path == '/home'
            ? ok(homeData())
            : ok({'session': newSession, 'user': account}));

    await start(tester, server, cache);
    expect(find.text('Hi Sam'), findsOneWidget);
    expect(find.textContaining('No connection'), findsNothing);

    online = false;
    await start(tester, server, cache);
    expect(find.text('Hi Sam'), findsOneWidget);
    expect(find.text('No connection. Saved content is shown.'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(DevLearnApp)));
    // not awaited: the request inside only progresses while the test pumps
    unawaited(container.read(authControllerProvider.notifier).logout());
    await tester.pumpAndSettle();
    expect(cache.entries, isEmpty);
    expect(find.textContaining('No connection'), findsNothing);
  });

  testWidgets('the Terms open from sign up, before logging in', (tester) async {
    final tokens = MemoryTokens();
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: FakeServer((_) => ok(null)))),
      ],
      child: const DevLearnApp(webFonts: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read the Terms'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(LegalScreen), findsOneWidget);
    expect(find.text('What DevLearn is'), findsOneWidget);
  });
}
