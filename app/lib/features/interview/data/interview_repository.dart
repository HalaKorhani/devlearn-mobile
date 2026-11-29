import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';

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

  Future<String> answer(String questionId, String text, int durationSec) async => (await _api
          .post('/interview/questions/$questionId/answers', body: {'text': text, 'durationSec': durationSec}))
      .map['id'] as String;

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

/// "3 days 4 h", "5 h 10 min".
String countdownText(Json c) {
  if (c['past'] == true) return 'Interview date passed';
  final days = c['days'] as int, hours = c['hours'] as int, minutes = c['minutes'] as int;
  if (days > 0) return 'In $days day${days == 1 ? '' : 's'} $hours h';
  return hours > 0 ? 'In $hours h $minutes min' : 'In $minutes min';
}
