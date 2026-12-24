import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';
import '../domain/voice.dart';

class InterviewRepository {
  InterviewRepository(this._api);

  final ApiClient _api;

  /// Reading a job post and writing questions takes the AI a while.
  static const _slow = Duration(seconds: 240);

  Future<Json> plans() async => (await _api.get('/interview/plans')).map;
  Future<Json> plan(String id) async => (await _api.get('/interview/plans/$id')).map;
  Future<Json> top(String planId) async => (await _api.get('/interview/plans/$planId/top-questions')).map;
  Future<Json> session(String id) async => (await _api.get('/interview/sessions/$id')).map;

  Future<Json> preview(Json when) async => (await _api.post('/interview/preview', body: when)).map;

  Future<String> create(Json plan) async =>
      (await _api.post('/interview/plans', body: plan, timeout: _slow)).map['planId'] as String;

  Future<void> rebuild(String id, Json changes) => _api.put('/interview/plans/$id', body: changes, timeout: _slow);
  Future<void> delete(String id) => _api.delete('/interview/plans/$id');
  Future<void> outcome(String id, String? outcome, String note) =>
      _api.put('/interview/plans/$id/outcome', body: {'outcome': outcome, 'note': note});

  Future<void> prepare(String sessionId) => _api.post('/interview/sessions/$sessionId/prepare', timeout: _slow);
  Future<void> finish(String sessionId) => _api.post('/interview/sessions/$sessionId/finish');

  /// With [delivery], how it sounded, the answer is saved as spoken.
  Future<String> answer(String questionId, String text, int durationSec, {Json? delivery}) async => (await _api.post(
        '/interview/questions/$questionId/answers',
        body: {'text': text, 'durationSec': durationSec, 'delivery': ?delivery},
      ))
          .map['id'] as String;

  Future<VoiceAccess> voice() async => VoiceAccess.fromJson((await _api.get('/interview/voice')).map);

  /// The interviewer's voice for a question or a fixed line: a link to the audio, or the words when there is none.
  Future<({String? url, String? text})> speak({String? phrase, String? questionId}) async {
    final line = (await _api.post(
      '/interview/voice/speak',
      body: phrase != null ? {'phrase': phrase} : {'questionId': questionId},
    ))
        .map;
    return (url: line['url'] as String?, text: line['text'] as String?);
  }

  /// A recording to text: { text, kind: answer | repeat | nothing, delivery, leftSec }.
  Future<Json> transcribe(Uint8List audio, int durationSec, String question, String speech) async => (await _api.post(
        '/interview/voice/transcribe',
        // built for each attempt: a form can only be sent once
        body: () => FormData.fromMap({
          'durationSec': '$durationSec',
          'question': question,
          'speech': speech,
          'audio': MultipartFile.fromBytes(audio, filename: 'answer.m4a'),
        }),
        timeout: const Duration(seconds: 90),
      ))
          .map;

  Future<Json> score(String answerId) async =>
      (await _api.post('/interview/answers/$answerId/score', timeout: _slow)).map;

  Future<void> rate(String answerId, String rating) =>
      _api.put('/interview/answers/$answerId/rating', body: {'rating': rating});
}

final interviewRepositoryProvider =
    Provider<InterviewRepository>((ref) => InterviewRepository(ref.watch(apiClientProvider)));

InterviewRepository _repo(Ref ref) {
  ref.watch(authControllerProvider.select((s) => s is AuthSignedIn ? s.account.id : null));
  return ref.watch(interviewRepositoryProvider);
}

final interviewsProvider = FutureProvider.autoDispose<Json>((ref) => _repo(ref).plans());
final interviewPlanProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) => _repo(ref).plan(id));

/// Without an answer from the server the voice choices stay hidden; typing always works.
final voiceAccessProvider = FutureProvider.autoDispose<VoiceAccess>((ref) => _repo(ref).voice());

/// "3 days 4 h", "5 h 10 min".
String countdownText(Json c) {
  if (c['past'] == true) return 'Interview date passed';
  final days = c['days'] as int, hours = c['hours'] as int, minutes = c['minutes'] as int;
  if (days > 0) return 'In $days day${days == 1 ? '' : 's'} $hours h';
  return hours > 0 ? 'In $hours h $minutes min' : 'In $minutes min';
}
