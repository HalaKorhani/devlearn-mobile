import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/routing/app_router.dart';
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
  int? secondsLeft;
  var outOfQuestions = false;
  var passed = false;
  const nextTrack = {
    'technologyId': 'kotlin',
    'technologyName': 'Kotlin',
    'progressPct': 50,
    'currentTopic': 'Classes',
    'nextLessonId': 'l9',
    'nextLessonTitle': 'Your first class',
    'nextKind': 'lesson',
  };

  Map<String, dynamic> question(String id, String prompt) => {
        'id': id,
        'prompt': prompt,
        'options': [
          {'id': '$id-a', 'text': 'val'},
          {'id': '$id-b', 'text': 'var'},
        ],
      };

  Reply route(RequestOptions r) {
    requests.add(r);
    switch (r.path) {
      case '/auth/refresh':
        return ok({'session': newSession, 'user': account});
      case '/home':
        return ok(homeData(tracks: passed ? [nextTrack] : const []));
      case '/quizzes/q1':
        return ok({'title': 'Topic quiz · Basics', 'trackSlug': 'kotlin', 'unlocked': true});
      case '/quizzes/q1/attempts':
        return ok({
          'id': 'att1',
          'secondsLeft': secondsLeft,
          'questions': [question('one', 'Which keyword is read-only?'), question('two', 'Which can change?')],
        });
      case '/attempts/att1/answers':
        final picked = (r.data as Map)['optionId'] as String;
        return ok({
          'optionId': picked,
          'correctOptionId': 'one-a',
          'isCorrect': picked == 'one-a',
          'explanation': 'val cannot be reassigned.',
        });
      case '/attempts/att1/finish':
        return ok({'scorePct': 50, 'passed': false});
      case '/quizzes/q1/review':
        return ok({
          'title': 'Topic quiz · Basics',
          'trackSlug': 'kotlin',
          'scorePct': passed ? 90 : 50,
          'passed': passed,
          'passMark': 70,
          'correct': 1,
          'wrong': 1,
          'durationSec': 65,
          'skillsUnlocked': <Object>[],
          'review': [
            {'questionId': 'two', 'prompt': 'Which can change?', 'correct': false, 'answer': 'var'},
            {'questionId': 'one', 'prompt': 'Which keyword is read-only?', 'correct': true},
          ],
        });
      case '/quizzes/q1/leaderboard':
        return ok({
          'total': 2,
          'top': [
            {'rank': 1, 'name': 'Sam L.', 'score_pct': 50, 'duration_sec': 65, 'me': true}
          ],
          'me': {'rank': 1, 'score_pct': 50, 'duration_sec': 65, 'hidden': false},
        });
      case '/lessons/l1/tutor':
        if (r.method == 'GET') {
          return ok({
            'status': {'remaining': outOfQuestions ? 0 : 1, 'can_ask': !outOfQuestions, 'period': 'once'},
            'messages': <Object>[],
          });
        }
        outOfQuestions = true;
        final q = (r.data as Map)['question'] as String;
        if (q == 'fail') return fail(502, 'The tutor could not answer just now.');
        return ok({
          'question': {'id': 'm1', 'role': 'user', 'content': q},
          'answer': {'id': 'm2', 'role': 'assistant', 'content': 'Think about reassignment.', 'helpful': null},
          'status': {'remaining': 0, 'can_ask': false, 'period': 'once'},
        });
      default:
        return ok(null);
    }
  }

  Future<void> open(WidgetTester tester, String location) async {
    requests = [];
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    final container = ProviderContainer(overrides: [
      tokenStoreProvider.overrideWithValue(tokens),
      apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: FakeServer(route))),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const DevLearnApp(webFonts: false)));
    await tester.pumpAndSettle();
    container.read(routerProvider).push(location);
    await tester.pumpAndSettle();
  }

  setUp(() {
    secondsLeft = null;
    outOfQuestions = false;
    passed = false;
  });

  testWidgets('a quiz checks one answer at a time, then shows the result and rankings', (tester) async {
    await open(tester, '/quizzes/q1');
    expect(find.text('Question 1 of 2'), findsOneWidget);
    // nothing to check until an option is picked, and nothing is revealed before checking
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Check answer')).onPressed, isNull);
    await tester.tap(find.text('var'));
    await tester.pumpAndSettle();
    expect(find.text('val cannot be reassigned.'), findsNothing);
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.text('Your answer'), findsOneWidget);
    expect(find.text('Correct'), findsOneWidget);

    await tester.tap(find.text('Next question'));
    await tester.pumpAndSettle();
    expect(find.text('Which can change?'), findsOneWidget);
    await tester.tap(find.text('var'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish quiz'));
    await tester.pumpAndSettle();

    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Not passed yet. You need 70%.'), findsOneWidget);
    expect(find.text("You're #1 of 2 on this quiz."), findsOneWidget);
    // a failed quiz leads with another try, and with what went wrong
    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
    expect(find.text('Worth another look'), findsOneWidget);
    expect(find.text('1. Which can change?'), findsOneWidget);
    await tester.tap(find.text("You're #1 of 2 on this quiz."));
    await tester.pumpAndSettle();
    expect(find.text('Sam L. (you)'), findsOneWidget);
    expect(requests.where((r) => r.path == '/attempts/att1/finish'), hasLength(1));
  });

  testWidgets('a passed quiz leads to the next lesson and hides right answers until asked', (tester) async {
    passed = true;
    await open(tester, '/quizzes/q1/result');
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('Your first class'), findsOneWidget);
    expect(find.text('2. Which keyword is read-only?'), findsNothing);
    await tester.tap(find.text('See all 2 answers'));
    await tester.pumpAndSettle();
    expect(find.text('2. Which keyword is read-only?'), findsOneWidget);

    await tester.tap(find.text('Continue with Classes'));
    await tester.pumpAndSettle();
    expect(requests.map((r) => r.path), contains('/lessons/l9'));
  });

  testWidgets('leaving a running quiz asks first', (tester) async {
    await open(tester, '/quizzes/q1');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Leave the quiz?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('Question 1 of 2'), findsOneWidget);
  });

  testWidgets('when the time runs out the attempt is finished', (tester) async {
    secondsLeft = 0;
    await open(tester, '/quizzes/q1');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.path == '/attempts/att1/finish'), hasLength(1));
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('the tutor answers, counts questions down and keeps a failed question', (tester) async {
    await open(tester, '/lessons/l1/tutor');
    expect(find.text('1 free question'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Why val?');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Think about reassignment.'), findsOneWidget);
    expect(find.text('No free questions left'), findsOneWidget);
    expect(find.text("You've used your free tutor question."), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byTooltip('Helpful'));
    await tester.pumpAndSettle();
    final rating = requests.lastWhere((r) => r.path == '/tutor/messages/m2/rating');
    expect(rating.data, {'helpful': true});
  });

  testWidgets('a question the tutor could not answer goes back in the box', (tester) async {
    await open(tester, '/lessons/l1/tutor');
    await tester.enterText(find.byType(TextField), 'fail');
    // the server gives the question back, so it can still be asked
    await tester.tap(find.byTooltip('Send'));
    outOfQuestions = false;
    await tester.pumpAndSettle();
    expect(find.text('The tutor could not answer just now.'), findsOneWidget);
  });
}
