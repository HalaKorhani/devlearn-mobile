import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/models.dart';

class LearningRepository {
  LearningRepository(this._api);

  final ApiClient _api;

  Future<Home> home() async => Home((await _api.get('/home')).map);

  Future<List<Domain>> domains() async => listOf((await _api.get('/domains')).map['items'], Domain.new);

  Future<(List<Technology>, int)> technologies({String? domainId, required int page, int limit = 20}) async {
    final query = Uri(queryParameters: {
      'page': '$page',
      'limit': '$limit',
      'domainId': ?domainId,
    }).query;
    final data = (await _api.get('/technologies?$query')).map;
    return (listOf(data['items'], Technology.new), data['total'] as int);
  }

  Future<TechnologyDetail> technology(String slug) async =>
      TechnologyDetail((await _api.get('/technologies/${Uri.encodeComponent(slug)}')).map);

  Future<List<SearchHit>> search(String q) async =>
      listOf((await _api.get('/search?q=${Uri.encodeQueryComponent(q)}')).data, SearchHit.new);

  Future<void> enroll(String technologyId, String level) =>
      _api.post('/enrollments', body: {'technologyId': technologyId, 'level': level});

  Future<Topic> topic(String id) async => Topic((await _api.get('/topics/$id')).map);

  Future<Lesson> lesson(String id) async => Lesson((await _api.get('/lessons/$id')).map);

  Future<void> completeLesson(String id, int timeSpentSec) =>
      _api.post('/lessons/$id/complete', body: {'timeSpentSec': timeSpentSec});

  Future<void> saveTip(String id, bool save) => save ? _api.put('/tips/$id/save') : _api.delete('/tips/$id/save');

  Future<void> visit() => _api.post('/visits', body: const <String, dynamic>{});

  Future<Json> catalog() async => (await _api.get('/onboarding/catalog')).map;

  Future<List<Json>> trackPreview(List<String> ids) async => [
        for (final p in (await _api.get('/onboarding/preview?technologyIds=${ids.join(',')}')).data as List) p as Json
      ];

  Future<void> completeOnboarding({
    required String level,
    required int sessionsPerDay,
    required List<String> goals,
    required List<String> technologyIds,
  }) =>
      _api.post('/onboarding', body: {
        'level': level,
        'sessionsPerDay': sessionsPerDay,
        'goals': goals,
        'technologyIds': technologyIds,
      });
}

final learningRepositoryProvider =
    Provider<LearningRepository>((ref) => LearningRepository(ref.watch(apiClientProvider)));

/// Everything below reloads when a different learner logs in.
LearningRepository _repo(Ref ref) {
  ref.watch(authControllerProvider.select((s) => s is AuthSignedIn ? s.account.id : null));
  return ref.watch(learningRepositoryProvider);
}

final homeProvider = FutureProvider.autoDispose<Home>((ref) => _repo(ref).home());
final domainsProvider = FutureProvider.autoDispose<List<Domain>>((ref) => _repo(ref).domains());
final technologyProvider =
    FutureProvider.autoDispose.family<TechnologyDetail, String>((ref, slug) => _repo(ref).technology(slug));
final topicProvider = FutureProvider.autoDispose.family<Topic, String>((ref, id) => _repo(ref).topic(id));
final lessonProvider = FutureProvider.autoDispose.family<Lesson, String>((ref, id) => _repo(ref).lesson(id));
