import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide fail;

import 'widget_test.dart' show FakeServer, MemoryTokens, Reply, account, fail, homeData, newSession, ok;

void main() {
  late List<RequestOptions> requests;
  var ready = false;
  var scoringFails = false;
  var canCreate = true;

  Map<String, dynamic> question(String id, String prompt) => {
        'id': id,
        'prompt': prompt,
        'kindText': 'Concept',
        'difficulty': 'easy',
        'why': 'They want the basics.',
        'answerSec': 120,
        'outline': ['A value that arrives later'],
        'mistakes': <Object>[],
        'followUps': <Object>[],
        'answers': <Object>[],
      };

  Reply route(RequestOptions r) {
    requests.add(r);
    switch (r.path) {
      case '/auth/refresh':
        return ok({'session': newSession, 'user': account});
      case '/home':
        return ok(homeData());
      case '/interview/plans':
        if (r.method == 'POST') return ok({'planId': 'p1'});
        return ok({
          'canCreate': canCreate,
          'plans': [
            {
              'id': 'p1',
              'jobTitle': 'Flutter developer',
              'company': 'Acme',
              'when': 'Mon 14 Dec · 10:00',
              'typesLabel': 'Technical interview',
              'past': false,
              'countdown': {'past': false, 'days': 3, 'hours': 4, 'minutes': 0},
              'readiness': 20,
              'sessionsDone': 0,
              'sessionsTotal': 2,
              'nextSession': null,
            }
          ],
        });
      case '/interview/plans/p1':
        return ok({
          'jobTitle': 'Flutter developer',
          'company': 'Acme',
          'typesLabel': 'Technical interview',
          'when': 'Monday 14 December 2026 at 10:00',
          'past': false,
          'countdown': {'past': false, 'days': 3, 'hours': 4, 'minutes': 0},
          'style': {'label': 'Balanced plan', 'text': 'One or two topics per session.'},
          'readiness': 20,
          'topQuestionCount': 10,
          'requirements': [
            {'key': 'dart', 'name': 'Dart', 'summary': '', 'mustHave': true, 'practised': false}
          ],
          'sessions': [
            {'id': 's1', 'when': 'Fri 11 Dec · 18:00', 'minutes': 60, 'state': 'upcoming', 'kindText': 'Learn and practise', 'focusNames': ['Dart']}
          ],
        });
      case '/interview/sessions/s1':
        return ok({
          'planId': 'p1',
          'session': {
            'id': 's1',
            'kind': 'learn',
            'kindText': 'Learn and practise',
            'status': 'upcoming',
            'questionsReady': ready,
            'keyPoints': [
              {'name': 'Dart', 'points': ['Futures and await']}
            ],
          },
          'questions': ready ? [question('q1', 'What is a Future?')] : <Object>[],
          'lessons': <Object>[],
        });
      case '/interview/sessions/s1/prepare':
        ready = true;
        return ok(null);
      case '/interview/questions/q1/answers':
        return ok({'id': 'a1'});
      case '/interview/answers/a1/score':
        if (scoringFails) return fail(503, 'The AI is not available.');
        return ok({
          'score': 82,
          'band': 'Strong answer',
          'feedback': {'verdict': 'Clear and correct.', 'strengths': ['Simple words'], 'missing': <Object>[], 'tip': 'Give an example.'},
        });
      case '/interview/voice':
        return ok({'allowed': false, 'interview': false, 'leftSec': 0});
      default:
        return ok(null);
    }
  }

  Future<void> start(WidgetTester tester) async {
    requests = [];
    ready = false;
    scoringFails = false;
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: FakeServer(route))),
      ],
      child: const DevLearnApp(webFonts: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Career'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Interviews'));
    await tester.pumpAndSettle();
  }

  Future<void> openSession(WidgetTester tester) async {
    await tester.tap(find.text('Flutter developer · Acme'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Fri 11 Dec'));
    await tester.pumpAndSettle();
  }

  setUp(() => canCreate = true);

  testWidgets('a session is prepared, reviewed, answered, scored and finished', (tester) async {
    await start(tester);
    expect(find.text('In 3 days 4 h'), findsOneWidget);
    await openSession(tester);

    // the first opening writes the questions, then shows what to read
    expect(requests.map((r) => r.path), contains('/interview/sessions/s1/prepare'));
    expect(find.text('Futures and await'), findsOneWidget);
    await tester.tap(find.text('Start the questions'));
    await tester.pumpAndSettle();

    expect(find.text('What is a Future?'), findsOneWidget);
    expect(find.text('A value that arrives later'), findsNothing); // not before answering
    await tester.tap(find.text('Save my answer'));
    await tester.pumpAndSettle();
    expect(find.text('Write your answer first.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'A result that comes later');
    await tester.tap(find.text('Save my answer'));
    await tester.pumpAndSettle();
    expect(find.text('82/100 · Strong answer'), findsOneWidget);
    expect(find.text('What a strong answer covers'), findsOneWidget);

    await tester.tap(find.text('See the summary'));
    await tester.pumpAndSettle();
    expect(find.text('Average score: 82/100'), findsOneWidget);
    await tester.tap(find.text('Finish session'));
    await tester.pumpAndSettle();
    expect(requests.map((r) => r.path), contains('/interview/sessions/s1/finish'));
    expect(find.text('Your sessions'), findsOneWidget);
  });

  testWidgets('when an answer cannot be scored the learner rates it', (tester) async {
    await start(tester);
    scoringFails = true;
    await openSession(tester);
    await tester.tap(find.text('Start the questions'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Something');
    await tester.tap(find.text('Save my answer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You can rate this answer yourself'), findsOneWidget);
    await tester.tap(find.text('Partly'));
    await tester.pumpAndSettle();
    expect(requests.lastWhere((r) => r.path == '/interview/answers/a1/rating').data, {'rating': 'partly'});
  });

  testWidgets('the free plan limit hides the new interview button', (tester) async {
    canCreate = false;
    await start(tester);
    expect(find.text('New interview'), findsNothing);
    expect(find.text('The free plan includes 1 upcoming interview at a time.'), findsOneWidget);
  });

  testWidgets('the new plan form asks for the job post, the date and free hours', (tester) async {
    await start(tester);
    await tester.tap(find.text('New interview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Paste the full job post (at least 200 characters).'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'We need a developer. ' * 15);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Pick the date and time of your interview.'), findsOneWidget);

    await tester.tap(find.text('Pick a date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make my plan'));
    await tester.pumpAndSettle();
    expect(find.text('Add at least one time you are free.'), findsOneWidget);
    expect(requests.where((r) => r.method == 'POST' && r.path == '/interview/plans'), isEmpty);
  });
}
