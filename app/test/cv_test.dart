import 'dart:convert';
import 'dart:io';

import 'package:devlearn/core/network/api_client.dart';
import 'package:devlearn/core/storage/token_store.dart';
import 'package:devlearn/features/auth/presentation/auth_controller.dart';
import 'package:devlearn/features/cv/domain/cv_pdf.dart';
import 'package:devlearn/main.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show FakeServer, MemoryTokens, Reply, account, homeData, newSession, ok;

Map<String, dynamic> sampleCv({int experiences = 1}) => {
      'id': 'c1',
      'name': 'My CV',
      'person': {
        'firstName': 'Sam',
        'lastName': 'Learner',
        'jobTitle': 'Flutter developer',
        'email': 'sam@example.com',
        'phone': '+961 1 234 567',
        'location': 'Beirut',
        'links': 'github.com/sam · linkedin.com/in/sam',
      },
      'summary': 'I build mobile apps and like clear code.',
      'experiences': [
        for (var i = 0; i < experiences; i++)
          {
            'id': 'e$i',
            'title': 'Developer',
            'company': 'Acme',
            'location': 'Remote',
            'period': 'Jan 2024 - Present',
            'bullets': ['Built a learning app used by 500 people', 'Cut load time by 40%'],
          }
      ],
      'educations': [
        {'id': 'ed1', 'degree': 'BSc Computer Science', 'school': 'LIU', 'period': '2020 - 2024', 'gpa': '3.5'}
      ],
      'projects': [
        {'id': 'p1', 'name': 'DevLearn', 'description': 'A learning platform', 'tech': ['Flutter', 'Supabase']}
      ],
      'skills': ['Flutter', 'Dart'],
      'suggestedSkills': ['Git'],
      'languages': ['English', 'Arabic'],
    };

void main() {
  late List<RequestOptions> requests;
  var saveStatus = 200;

  Reply route(RequestOptions r) {
    requests.add(r);
    switch (r.path) {
      case '/auth/refresh':
        return ok({'session': newSession, 'user': account});
      case '/home':
        return ok(homeData());
      case '/cv-templates':
        return ok([
          {'slug': 'clean', 'name': 'Clean'},
          {'slug': 'sidebar', 'name': 'Sidebar'},
        ]);
      case '/cvs':
        return ok([
          {
            'id': 'c1',
            'name': 'My CV',
            'targetRole': 'Flutter developer',
            'template': 'Clean',
            'atsScore': 62,
            'updated': '2 days ago',
            'isDefault': true,
            'tailoredFor': null,
          }
        ]);
      case '/cvs/c1':
        if (r.method == 'PUT') {
          if (saveStatus == 409) {
            return (409, {'success': false, 'message': 'This CV was changed in another tab or device.'});
          }
          return ok({'updatedAt': 'v2', 'ats': {'score': 70, 'checks': <Object>[]}, 'completion': {'summary': true}});
        }
        return ok({
          'cv': sampleCv(),
          'updatedAt': 'v1',
          'template': 'clean',
          'ats': {
            'score': 62,
            'checks': [
              {'rule': 'contact_info', 'score': 1, 'weight': 10}
            ],
          },
          'completion': {'personal': true},
        });
      case '/cvs/c1/tailor/analyse':
        return ok({
          'keywords': ['Flutter', 'Docker'],
          'excluded': <Object>[],
          'changes': [
            {'id': 'job-title', 'kind': 'job-title', 'status': 'pending', 'section': 'Job title', 'oldText': 'Flutter developer', 'newText': 'Mobile developer'}
          ],
          'before': 50,
          'after': 50,
          'gaps': ['Docker'],
          'canRewrite': true,
          'trial': {'allowed': false},
        });
      case '/cvs/c1/tailor/review':
        final body = r.data as Map;
        return ok({
          'changes': body['changes'],
          'before': 50,
          'after': body['claim'] == 'Docker' ? 100 : 50,
          'gaps': body['claim'] == 'Docker' ? <Object>[] : ['Docker'],
        });
      case '/cvs/c1/tailor/apply':
        return ok({'id': 'c1'});
      default:
        return ok(null);
    }
  }

  Future<void> start(WidgetTester tester) async {
    requests = [];
    saveStatus = 200;
    tester.view.physicalSize = const Size(400, 1200);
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
  }

  Iterable<RequestOptions> saves() => requests.where((r) => r.method == 'PUT');

  testWidgets('editing a section saves by itself after a pause', (tester) async {
    await start(tester);
    expect(find.text('My CV · Default'), findsOneWidget);
    await tester.tap(find.text('My CV · Default'));
    await tester.pumpAndSettle();
    expect(find.text('All changes saved'), findsOneWidget);

    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'A new summary');
    await tester.pump(const Duration(milliseconds: 500));
    expect(saves(), isEmpty); // still typing
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(saves(), hasLength(1));
    final sent = jsonDecode(jsonEncode(saves().single.data)) as Map;
    expect(sent['updatedAt'], 'v1');
    expect(sent['cv']['summary'], 'A new summary');
    expect(sent['cv']['experiences'], hasLength(1)); // nothing else is lost
  });

  testWidgets('a CV changed elsewhere is not overwritten', (tester) async {
    await start(tester);
    await tester.tap(find.text('My CV · Default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();

    saveStatus = 409;
    await tester.tap(find.text('Git')); // a skill earned in quizzes
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('This CV was changed in another tab or device.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Kotlin');
    await tester.tap(find.byTooltip('Add'));
    await tester.pump(const Duration(seconds: 2));
    expect(saves(), hasLength(1)); // no further attempts until reloaded
  });

  testWidgets('tailoring shows the match, takes a claimed skill and saves a copy', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('CV actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tailor to a job'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), 'We need a developer who knows Flutter and Docker well.');
    await tester.tap(find.text('Analyse'));
    await tester.pumpAndSettle();
    expect(find.text('50% → 50%'), findsOneWidget);
    expect(find.text('Free AI trial used'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'Docker'));
    await tester.pumpAndSettle();
    expect(find.text('50% → 100%'), findsOneWidget);

    await tester.tap(find.text('Save tailored CV'));
    await tester.pumpAndSettle();
    expect(requests.map((r) => r.path), contains('/cvs/c1/tailor/apply'));
  });

  test('every template makes a PDF, also over several pages', () async {
    for (final template in ['clean', 'sidebar', 'accent', 'classic']) {
      final bytes = await buildCvPdf(sampleCv(experiences: 14), template);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-', reason: template);
      final out = Platform.environment['CV_PDF_OUT'];
      if (out != null) File('$out/$template.pdf').writeAsBytesSync(await buildCvPdf(sampleCv(), template));
    }
    // an empty CV still builds
    expect(await buildCvPdf({'name': 'Empty', 'person': <String, dynamic>{}}, 'clean'), isNotEmpty);
  });
}
