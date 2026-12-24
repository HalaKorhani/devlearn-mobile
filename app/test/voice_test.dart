import 'dart:async';
import 'dart:typed_data';

import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/routing/app_router.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/features/interview/data/voice_devices.dart';
import 'package:devlearn/features/interview/domain/voice.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide fail;

import 'widget_test.dart' show FakeServer, MemoryTokens, Reply, account, fail, homeData, newSession, ok;

class FakeMicrophone implements Microphone {
  bool allow = true;
  bool recording = false;
  int kept = 0;
  StreamController<double>? _levels;

  /// Speaks or stays silent for [seconds].
  void hear(double db, double seconds) {
    for (var i = 0; i < seconds * 10 && recording; i++) {
      _levels?.add(db);
    }
  }

  @override
  Future<bool> allowed() async => allow;
  @override
  Future<void> start() async {
    recording = true;
    kept = 1;
    _levels = StreamController<double>.broadcast(sync: true);
  }

  @override
  Stream<double> levels() => _levels!.stream;
  @override
  Future<({Uint8List bytes, String path})> stop() async {
    recording = false;
    return (bytes: Uint8List.fromList([1, 2, 3]), path: 'answer.m4a');
  }

  @override
  Future<void> discard() async {
    recording = false;
    kept = 0;
  }

  @override
  Future<void> dispose() => discard();
}

class FakeSpeaker implements Speaker {
  final said = <String>[];
  bool audioWorks = true;

  @override
  Future<bool> playUrl(String url) async {
    if (audioWorks) said.add(url);
    return audioWorks;
  }

  @override
  Future<bool> playFile(String path) async => true;
  @override
  Future<void> say(String text) async => said.add('voice: $text');
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  group('speech meter', () {
    test('tells speech from silence in a quiet and in a noisy room', () {
      for (final (room, voice) in [(-60.0, -30.0), (-35.0, -12.0)]) {
        final meter = SpeechMeter()..add(-160);
        for (var i = 0; i < 20; i++) {
          meter.add(room);
        }
        expect(meter.heard, isFalse, reason: 'room at $room');
        expect(meter.add(voice), isTrue);
        for (var i = 0; i < 50; i++) {
          meter.add(room);
        }
        expect(meter.quietFor, const Duration(seconds: 5));
      }
    });
  });

  test('the interviewer opens, moves on in different ways and announces the last question', () {
    expect([for (var i = 0; i < 7; i++) leadLine(i, 7)], ['intro', 'next', 'next2', 'next3', 'next4', 'next', 'last']);
  });

  test('the report averages the scores and starts with the weakest answer', () {
    Turn turn(String id, int points, {List<String> missing = const []}) => Turn.answered(
          {'id': id, 'answerSec': 90},
          answerId: id,
          text: '',
          durationSec: 30,
          delivery: {'words': 60, 'filler_words': 2, 'tips': ['Slow down.']},
        )..score = {
            'score': points,
            'feedback': {'strengths': ['Good $id'], 'missing': missing, 'tip': ''},
          };
    final report = VoiceReport([turn('a', 90), turn('b', 40, missing: ['Keys']), Turn.skipped({'id': 'c'})]);
    expect(report.overall, 65);
    expect(report.band, 'Partly there');
    expect(report.improvements, ['Keys', 'Slow down.']);
    expect(report.strengths.first, 'Good a');
    expect(report.delivery, containsPair('pace_wpm', 120));
    expect(report.delivery['filler_words'], 4);
    expect(VoiceReport([]).overall, isNull);
  });

  group('screens', () {
    late FakeMicrophone mic;
    late FakeSpeaker speaker;
    late List<RequestOptions> requests;
    late List<Map<String, dynamic>> transcripts;
    late Map<String, dynamic> access;
    var overLimit = false;
    var saveFails = false;
    final awake = <bool>[];

    Map<String, dynamic> question(String id, String prompt) => {
          'id': id, 'prompt': prompt, 'kindText': 'Concept', 'difficulty': 'easy', 'why': '', 'answerSec': 90,
          'outline': ['Keys'], 'mistakes': <Object>[], 'followUps': <Object>[], 'answers': <Object>[],
        };
    Map<String, dynamic> heard(String text, [String kind = 'answer']) => {
          'text': text, 'kind': kind, 'leftSec': 500,
          'delivery': {'pace_wpm': 138, 'filler_words': 3, 'hedges': 1, 'long_pauses': 0, 'words': 40, 'tips': <Object>[]},
        };

    Reply route(RequestOptions r) {
      requests.add(r);
      switch (r.path) {
        case '/auth/refresh':
          return ok({'session': newSession, 'user': account});
        case '/home':
          return ok(homeData());
        case '/interview/voice':
          return ok(access);
        case '/interview/voice/speak':
          final body = r.data as Map;
          return ok({'url': body['phrase'] ?? body['questionId'], 'text': body['phrase'] == null ? null : 'the words'});
        case '/interview/voice/transcribe':
          return overLimit ? fail(402, "You have used today's voice minutes.") : ok(transcripts.removeAt(0));
        case '/interview/plans/p1/top-questions':
          return ok({'title': 'Most likely questions', 'questions': [question('q1', 'What is React?'), question('q2', 'What are hooks?')]});
        case '/interview/questions/q1/answers' || '/interview/questions/q2/answers':
          return saveFails ? fail(400, 'Not saved.') : ok({'id': 'a1'});
        case '/interview/answers/a1/score':
          return ok({
            'score': 62, 'band': 'Partly there',
            'feedback': {'verdict': 'A fair start.', 'strengths': ['Clear'], 'missing': ['Say what keys do'], 'tip': ''},
          });
        default:
          return ok(null);
      }
    }

    int count(String path) => requests.where((r) => r.path == path).length;

    Future<void> open(WidgetTester tester, String path) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final tokens = MemoryTokens(const Session(accessToken: 'a1', refreshToken: 'r1'));
      final container = ProviderContainer(overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(ApiClient(baseUrl: 'http://test', tokens: tokens, adapter: FakeServer(route))),
        microphoneProvider.overrideWithValue(mic),
        speakerProvider.overrideWithValue(speaker),
        keepAwakeProvider.overrideWithValue((on) async => awake.add(on)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const DevLearnApp(webFonts: false)));
      await tester.pumpAndSettle();
      unawaited(container.read(routerProvider).push(path));
      await tester.pumpAndSettle();
    }

    Future<void> startInterview(WidgetTester tester) async {
      await open(tester, '/interview/plans/p1/voice');
      await tester.tap(find.text('Start the interview'));
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester) async {
      mic
        ..hear(-60, 1)
        ..hear(-25, 3)
        ..hear(-60, 5);
      await tester.pumpAndSettle();
    }

    setUp(() {
      mic = FakeMicrophone();
      speaker = FakeSpeaker();
      requests = [];
      transcripts = [];
      access = {'allowed': true, 'interview': true, 'leftSec': 600};
      overLimit = saveFails = false;
      awake.clear();
    });

    testWidgets('runs hands-free from the first question to the report', (tester) async {
      transcripts = [heard('Can you repeat the question?', 'repeat'), heard('Um', 'nothing'), heard('A library'), heard('Functions')];
      await startInterview(tester);
      expect(speaker.said, ['intro', 'q1']);
      expect(find.text('Question 1 of 2'), findsOneWidget);
      expect(find.text('What is React?'), findsOneWidget);
      expect(find.text('Listening'), findsOneWidget);
      expect(awake, [true]);

      await answer(tester); // asks to hear it again
      expect(speaker.said.sublist(2), ['repeat', 'q1']);
      await answer(tester); // says nothing useful
      expect(speaker.said.last, 'no_answer');
      expect(count('/interview/questions/q1/answers'), 0);

      await answer(tester);
      final saved = requests.firstWhere((r) => r.path == '/interview/questions/q1/answers').data as Map;
      expect(saved['text'], 'A library');
      expect(saved['delivery'], containsPair('pace_wpm', 138));
      expect(find.text('Question 2 of 2'), findsOneWidget);
      expect(speaker.said.sublist(5), ['last', 'q2']);

      await answer(tester);
      expect(find.text('Your report'), findsOneWidget);
      expect(speaker.said.last, 'outro');
      expect(find.text('62'), findsOneWidget);
      expect(find.text('2 of 2 answered, 0:02 speaking'), findsOneWidget);
      expect(find.text('Say what keys do'), findsOneWidget);
      expect(mic.kept, 0); // no recording stays on the phone

      await tester.tap(find.text('Back to your plan'));
      await tester.pumpAndSettle();
      expect(awake, [true, false]);
    });

    testWidgets('the phone reads the words when there is no audio', (tester) async {
      speaker.audioWorks = false;
      await startInterview(tester);
      expect(speaker.said, ['voice: the words', 'voice: What is React?']);
      expect(find.text('Listening'), findsOneWidget);
    });

    testWidgets('two quick taps on Skip skip one question, and ending asks first', (tester) async {
      await startInterview(tester);
      await tester.tap(find.text('Skip'));
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('Question 2 of 2'), findsOneWidget);

      await tester.tap(find.text('End'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep going'));
      await tester.pumpAndSettle();
      expect(find.text('Question 2 of 2'), findsOneWidget);
      await tester.tap(find.text('End'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'End').last);
      await tester.pumpAndSettle();
      expect(find.text('No answers this time'), findsOneWidget);
      expect(mic.recording, isFalse);
    });

    testWidgets('waits in the background, and does not send a silent recording', (tester) async {
      transcripts = [heard('A library')];
      await startInterview(tester);
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(mic.recording, isFalse);
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('paused'), findsOneWidget);

      await tester.tap(find.text('Answer again'));
      await tester.pumpAndSettle();
      mic.hear(-60, 45);
      await tester.pumpAndSettle();
      expect(find.textContaining("didn't hear anything"), findsOneWidget);
      expect(count('/interview/voice/transcribe'), 0);
    });

    testWidgets('ends with the report when today\'s voice minutes run out', (tester) async {
      overLimit = true;
      await startInterview(tester);
      await answer(tester);
      expect(find.text("You have used today's voice minutes."), findsOneWidget);
      expect(find.text('Your report'), findsOneWidget);
    });

    testWidgets('does not start without the microphone or without the plan', (tester) async {
      mic.allow = false;
      await startInterview(tester);
      expect(find.textContaining('may not use the microphone'), findsOneWidget);
      expect(speaker.said, isEmpty);
    });

    testWidgets('is locked on the free plan', (tester) async {
      access = {'allowed': true, 'interview': false, 'leftSec': 300};
      await open(tester, '/interview/plans/p1/voice');
      expect(find.text('The voice interview is part of the Pro and Ultra plans.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start the interview')).onPressed, isNull);
    });

    testWidgets('answers one question out loud, and a failed save is not transcribed twice', (tester) async {
      transcripts = [heard('A library')];
      saveFails = true;
      await open(tester, '/interview/plans/p1/top?mode=speak');
      await tester.tap(find.text('Start recording'));
      await tester.pump();
      mic.hear(-25, 2);
      await tester.pump();
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get my score'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved.'), findsOneWidget);

      saveFails = false;
      await tester.tap(find.text('Get my score'));
      await tester.pumpAndSettle();
      expect(count('/interview/voice/transcribe'), 1);
      expect(find.text('62/100 · Partly there'), findsOneWidget);
      expect(find.text('138'), findsOneWidget);
    });
  });
}
