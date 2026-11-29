import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/network/api_exception.dart';
import 'package:devlearn/core/routing/app_router.dart';
import 'package:devlearn/core/routing/routes.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/core/utils/validators.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryTokens implements TokenStore {
  MemoryTokens([this.session]);
  Session? session;

  @override
  Future<Session?> read() async => session;
  @override
  Future<void> write(Session value) async => session = value;
  @override
  Future<void> clear() async => session = null;
}

typedef Reply = (int, Map<String, dynamic>);

/// Answers requests from a function instead of the network. A null answer means "no connection".
class FakeServer implements HttpClientAdapter {
  FakeServer(this.handle);
  final FutureOr<Reply?> Function(RequestOptions request) handle;
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add(options.path);
    final answer = await handle(options);
    if (answer == null) {
      throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
    }
    return ResponseBody.fromString(jsonEncode(answer.$2), answer.$1, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Reply ok(Object? data) => (200, {'success': true, 'data': data, 'message': null, 'errors': null});
Reply fail(int status, String message) =>
    (status, {'success': false, 'data': null, 'message': message, 'errors': [message]});

const account = {
  'id': 'u1',
  'email': 'test@example.com',
  'firstName': 'Sam',
  'lastName': 'Learner',
  'avatarUrl': null,
  'onboardingDone': true,
};
const newSession = {'accessToken': 'a2', 'refreshToken': 'r2', 'expiresAt': 1};

Map<String, dynamic> homeData({List<Map<String, dynamic>> tracks = const []}) => {
      'firstName': 'Sam',
      'message': tracks.isEmpty ? null : '1 of 2 lessons done in Kotlin. Keep going.',
      'tracks': tracks,
      'upNext': [
        if (tracks.isNotEmpty) {'id': 'l2', 'title': 'Functions', 'subtitle': 'Basics · 12 min', 'kind': 'lesson'}
      ],
      'streak': {'currentDays': 3, 'longestDays': 5, 'weekDone': [true, true, true, false, false, false, false]},
      'readiness': {'overall': 25, 'skills': 50, 'cv': 0, 'interview': null},
      'tip': null,
      'articles': <Object>[],
      'interview': null,
    };

void main() {
  group('ApiClient', () {
    test('renews the session once for requests that fail together, then retries them', () async {
      final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
      final server = FakeServer((r) async {
        if (r.path == '/auth/refresh') {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return ok({'session': newSession});
        }
        return r.headers['Authorization'] == 'Bearer a2' ? ok({'n': 1}) : fail(401, 'expired');
      });
      final api = ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server);

      final results = await Future.wait([api.get('/one'), api.get('/two')]);

      expect(results.map((r) => r.map['n']), [1, 1]);
      expect(server.calls.where((p) => p == '/auth/refresh'), hasLength(1));
      expect(tokens.session!.refreshToken, 'r2');
    });

    test('logs out when the refresh token is refused', () async {
      final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
      final server = FakeServer((r) => fail(401, 'Your session has ended. Please log in again.'));
      final api = ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server);
      String? ended;
      api.onSessionEnded = (m) => ended = m;

      await expectLater(api.get('/profile'), throwsA(isA<ApiException>()));
      expect(tokens.session, isNull);
      expect(ended, contains('log in again'));
    });

    test('keeps the session when the refresh cannot reach the server', () async {
      final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
      final server = FakeServer((r) => r.path == '/auth/refresh' ? null : fail(401, 'expired'));
      final api = ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server);

      await expectLater(api.get('/profile'),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('No connection'))));
      expect(tokens.session, isNotNull);
    });
  });

  test('routing guards', () {
    expect(authRedirect(const AuthStarting(), Routes.home), Routes.splash);
    expect(authRedirect(const AuthSignedOut(), Routes.profile), Routes.welcome);
    expect(authRedirect(const AuthSignedOut(), Routes.login), isNull);
  });

  test('password strength matches the website', () {
    expect(passwordScore(''), 0);
    expect(passwordScore('abc'), 1);
    expect(passwordScore('abcefgh1'), 2);
    expect(passwordScore('abcdefgh'), 1); // a letter d is not a digit
    expect(passwordScore('Abcdefgh1234!'), 4);
  });

  Future<void> start(WidgetTester tester, MemoryTokens tokens, FakeServer server) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server)),
      ],
      child: const DevLearnApp(webFonts: false),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a new visitor can open log in, sees field errors, then logs in', (tester) async {
    final tokens = MemoryTokens();
    final server = FakeServer((r) {
      if (r.path == '/home') return ok(homeData());
      if (r.path == '/visits') return ok(null);
      final body = r.data as Map;
      return body['password'] == 'right-password'
          ? ok({'session': newSession, 'user': account})
          : fail(400, 'Invalid login credentials');
    });
    await start(tester, tokens, server);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Log in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email'), findsOneWidget);
    expect(server.calls, isEmpty);

    await tester.enterText(find.byType(TextFormField).at(0), 'test@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid login credentials'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), 'right-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Hi Sam'), findsOneWidget);
    expect(tokens.session!.accessToken, 'a2');
  });

  testWidgets('a saved session logs in on start and the profile loads', (tester) async {
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    final server = FakeServer((r) => switch (r.path) {
          '/auth/refresh' => ok({'session': newSession, 'user': account}),
          '/home' => ok(homeData()),
          _ => ok({
              'profile': {...account, 'timezone': 'Asia/Beirut', 'language': 'en', 'gender': null, 'country': 'LB'},
              'learning': null,
            }),
        });
    await start(tester, tokens, server);
    expect(find.text('Hi Sam'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Sam Learner'), findsOneWidget);
    expect(find.text('Lebanon'), findsOneWidget);

    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
  });

  testWidgets('an unreachable server offers a retry instead of logging out', (tester) async {
    var online = false;
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    final server = FakeServer((r) => !online
        ? null
        : r.path == '/home'
            ? ok(homeData())
            : ok({'session': newSession, 'user': account}));
    await start(tester, tokens, server);
    expect(find.text('Try again'), findsOneWidget);
    expect(tokens.session, isNotNull);

    online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Hi Sam'), findsOneWidget);
  });

  testWidgets('password reset goes email, code, new password, without logging in', (tester) async {
    final tokens = MemoryTokens();
    String? resetAuth;
    final server = FakeServer((r) {
      if (r.path == '/auth/verify') return ok({'session': newSession, 'user': account});
      if (r.path == '/auth/reset-password') resetAuth = r.headers['Authorization'] as String?;
      return ok(null);
    });
    await start(tester, tokens, server);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Log in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'test@example.com');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Verify code'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a new password'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'brand-new-pass');
    await tester.enterText(find.byType(TextFormField).at(1), 'brand-new-pass');
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();

    expect(find.text('Password updated'), findsOneWidget);
    expect(resetAuth, 'Bearer a2');
    expect(tokens.session, isNull);
  });
}
