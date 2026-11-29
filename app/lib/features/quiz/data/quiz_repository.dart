import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';
import '../domain/quiz.dart';

class QuizRepository {
  QuizRepository(this._api);

  final ApiClient _api;

  Future<QuizInfo> info(String quizId) async => QuizInfo((await _api.get('/quizzes/$quizId')).map);

  /// Starts an attempt, or resumes the open one.
  Future<Attempt> start(String quizId) async => Attempt((await _api.post('/quizzes/$quizId/attempts')).map);

  Future<Verdict> answer(String attemptId, String questionId, String optionId) async => Verdict(
      (await _api.post('/attempts/$attemptId/answers', body: {'questionId': questionId, 'optionId': optionId})).map);

  Future<void> finish(String attemptId) => _api.post('/attempts/$attemptId/finish');

  Future<QuizResult> review(String quizId) async => QuizResult((await _api.get('/quizzes/$quizId/review')).map);

  Future<Json> leaderboard(String quizId) async => (await _api.get('/quizzes/$quizId/leaderboard')).map;
}

final quizRepositoryProvider = Provider<QuizRepository>((ref) => QuizRepository(ref.watch(apiClientProvider)));

final quizResultProvider = FutureProvider.autoDispose
    .family<QuizResult, String>((ref, id) => ref.watch(quizRepositoryProvider).review(id));

final leaderboardProvider =
    FutureProvider.autoDispose.family<Json, String>((ref, id) => ref.watch(quizRepositoryProvider).leaderboard(id));
