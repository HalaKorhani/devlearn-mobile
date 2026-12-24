import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show FakeServer, MemoryTokens, Reply, account, homeData, newSession, ok;

const track = {
  'technologyId': 'kotlin',
  'technologyName': 'Kotlin',
  'domainName': 'Mobile',
  'progressPct': 50,
  'lessonsDone': 1,
  'lessonCount': 2,
  'currentTopic': 'Basics',
  'nextLessonId': 'l2',
  'nextLessonTitle': 'Functions',
  'nextKind': 'lesson',
};

Map<String, dynamic> summary(String id, String title, int order, bool done) =>
    {'id': id, 'title': title, 'order': order, 'durationMin': 10, 'status': done ? 'completed' : 'not_started'};

void main() {
  var completed = false;
  late List<RequestOptions> requests;

  Reply route(RequestOptions r, {bool onboarded = true}) {
    requests.add(r);
    switch (r.path) {
      case '/auth/refresh':
        return ok({
          'session': newSession,
          'user': {...account, 'onboardingDone': onboarded}
        });
      case '/home':
        return ok(homeData(tracks: [track]));
      case '/onboarding/catalog':
        return ok({
          'domains': [
            {'id': 'd1', 'name': 'Mobile'}
          ],
          'technologies': [
            {'id': 't1', 'domainId': 'd1', 'name': 'Kotlin', 'slug': 'kotlin', 'subtitle': '', 'levelLessons': [39, 44]},
            {'id': 't2', 'domainId': 'd1', 'name': 'Swift', 'slug': 'swift', 'subtitle': '', 'levelLessons': <int>[]},
          ],
        });
      case '/domains':
        return ok({
          'items': [
            {'id': 'd1', 'name': 'Mobile'}
          ]
        });
      case '/technologies/kotlin':
        return ok({
          'technology': {
            'id': 't1',
            'slug': 'kotlin',
            'name': 'Kotlin',
            'topics': [
              {'id': 'p1', 'name': 'Basics', 'order': 1, 'lessonCount': 2, 'lessonsDone': 1, 'status': 'current'},
              {'id': 'p2', 'name': 'Later', 'order': 2, 'lessonCount': 3, 'status': 'locked'},
            ],
          },
          'enrolledLevel': null,
          'levels': [
            {'level': 'junior', 'description': null, 'estimatedWeeks': 10, 'publishedTopics': 2},
            {'level': 'mid', 'description': null, 'estimatedWeeks': null, 'publishedTopics': 0},
          ],
        });
      case '/technologies?page=1&limit=20':
        return ok({
          'total': 2,
          'items': [
            {'id': 't1', 'slug': 'kotlin', 'name': 'Kotlin', 'lessonCount': 2},
            {'id': 't3', 'slug': 'sql', 'name': 'SQL', 'lessonCount': 28},
          ],
        });
      case '/topics/p1':
        return ok({
          'lessons': [summary('l1', 'Variables', 1, true), summary('l2', 'Functions', 2, completed)],
          'quiz': {'id': 'q1', 'questionCount': 10, 'passMark': 70, 'unlocked': completed},
          'quizPassed': false,
        });
      case '/lessons/l2':
        return ok({
          'lesson': {
            'id': 'l2',
            'title': 'Functions',
            'topicName': 'Basics',
            'technologyName': 'Kotlin',
            'readingMin': 4,
            'exerciseMin': 6,
            'status': completed ? 'completed' : 'not_started',
            'blocks': [
              {'type': 'heading', 'data': {'text': 'What is a function?'}},
              {'type': 'code', 'data': {'source': 'fun hi() = println("hi")', 'language': 'kotlin'}},
              {'type': 'callout', 'data': {'kind': 'tip', 'text': 'Name it after what it does.'}},
              {'type': 'steps', 'data': {'items': [{'title': 'Declare', 'text': 'Use fun'}]}},
              {'type': 'scenario', 'data': {'title': 'In an app', 'text': 'A login button calls one.'}},
              {'type': 'exercise', 'data': {'title': 'Write one', 'text': 'Greet a name.'}},
              {'type': 'something-new', 'data': <String, dynamic>{}},
            ],
            'faqs': <Object>[],
          },
          'siblings': [summary('l1', 'Variables', 1, true), summary('l2', 'Functions', 2, completed)],
          'quiz': {'id': 'q1', 'questionCount': 10, 'passMark': 70, 'unlocked': completed},
        });
      case '/lessons/l2/complete':
        completed = true;
        return ok(null);
      default:
        return ok(null);
    }
  }

  Future<void> start(WidgetTester tester, {bool onboarded = true}) async {
    completed = false;
    requests = [];
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
    final server = FakeServer((r) => route(r, onboarded: onboarded));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: server)),
      ],
      child: const DevLearnApp(webFonts: false),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a new learner is taken through onboarding and lands on Home', (tester) async {
    await start(tester, onboarded: false);
    expect(find.text('What do you want to learn?'), findsOneWidget);

    // a technology without lessons cannot be picked
    await tester.tap(find.text('Swift'));
    await tester.pumpAndSettle();
    expect(find.text('Pick a technology'), findsOneWidget);

    await tester.tap(find.text('Kotlin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Student'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get my first job'));
    await tester.tap(find.text('Start learning'));
    await tester.pumpAndSettle();

    final sent = requests.firstWhere((r) => r.path == '/onboarding').data as Map;
    expect(sent, {'level': 'student', 'sessionsPerDay': 2, 'goals': ['first_job'], 'technologyIds': ['t1']});
    expect(find.text('Hi Sam'), findsOneWidget);
  });

  testWidgets('Home continues to the lesson, and completing the last one offers the quiz', (tester) async {
    await start(tester);
    expect(find.text('1 of 2 lessons done in Kotlin. Keep going.'), findsOneWidget);
    expect(requests.map((r) => r.path), contains('/visits'));

    await tester.tap(find.text('Continue lesson'));
    await tester.pumpAndSettle();
    expect(find.text('Lesson 2 of 2'), findsOneWidget);
    expect(find.text('What is a function?'), findsOneWidget);
    expect(find.text('fun hi() = println("hi")'), findsOneWidget);
    expect(find.text('Write one'), findsOneWidget);
    expect(find.text('Previous: Variables'), findsOneWidget);
    expect(find.text('Take the topic quiz'), findsNothing);

    await tester.tap(find.text('Complete lesson'));
    await tester.pumpAndSettle();
    expect(find.text('Take the topic quiz'), findsOneWidget);
    expect(find.text('10 questions · pass 70%'), findsOneWidget);
    final sent = requests.firstWhere((r) => r.path == '/lessons/l2/complete').data as Map;
    expect(sent.keys, ['timeSpentSec']);
  });

  testWidgets('a track shows its levels, opens the current topic and keeps later ones locked', (tester) async {
    await start(tester);
    await tester.tap(find.text('See the track'));
    await tester.pumpAndSettle();

    expect(find.text('Fresh / Junior'), findsOneWidget);
    expect(find.text('Coming soon'), findsOneWidget);
    expect(find.text('Enroll'), findsOneWidget);
    expect(find.text('Variables'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, '2. Later')).enabled, isFalse);

    await tester.tap(find.text('Enroll'));
    await tester.pumpAndSettle();
    final sent = requests.firstWhere((r) => r.path == '/enrollments').data as Map;
    expect(sent, {'technologyId': 't1', 'level': 'junior'});
  });

  testWidgets('Learn shows my track first and does not repeat it in the catalogue', (tester) async {
    await start(tester);
    await tester.tap(find.text('Learn'));
    await tester.pumpAndSettle();
    expect(find.text('Keep going'), findsOneWidget);
    expect(find.text('Kotlin'), findsOneWidget);
    expect(find.text('28 lessons'), findsOneWidget);
    await tester.tap(find.text('Kotlin'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your level'), findsOneWidget);
  });
}
