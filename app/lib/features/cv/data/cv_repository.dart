import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../learning/domain/models.dart';

/// The CV is kept as the server's JSON, so nothing the app does not show gets lost on the way back.
class CvRepository {
  CvRepository(this._api);

  final ApiClient _api;

  /// AI and PDF reading can take a while.
  static const _slow = Duration(seconds: 150);

  Future<List<Json>> list() async => listOf((await _api.get('/cvs')).data, (j) => j);
  Future<List<Json>> templates() async => listOf((await _api.get('/cv-templates')).data, (j) => j);
  Future<List<Json>> history() async => listOf((await _api.get('/cv-tailorings')).data, (j) => j);
  Future<Json> get(String id) async => (await _api.get('/cvs/$id')).map;

  Future<Json> save(String id, Json cv, String updatedAt) async =>
      (await _api.put('/cvs/$id', body: {'cv': cv, 'updatedAt': updatedAt})).map;

  Future<String> create(String name, String targetRole, String? template) async => (await _api.post('/cvs', body: {
        'name': name,
        if (targetRole.isNotEmpty) 'targetRole': targetRole,
        'template': ?template,
      }))
          .map['id'] as String;

  Future<void> rename(String id, String name) => _api.patch('/cvs/$id/name', body: {'name': name});
  Future<void> setTemplate(String id, String slug) => _api.post('/cvs/$id/template', body: {'template': slug});
  Future<String?> duplicate(String id) async => (await _api.post('/cvs/$id/duplicate')).message;
  Future<String?> setDefault(String id) async => (await _api.post('/cvs/$id/default')).message;
  Future<String?> delete(String id) async => (await _api.delete('/cvs/$id')).message;

  Future<Json> importPdf(Uint8List bytes, String name) async => (await _api.post(
        '/cvs/import',
        // built again for a retry: a form can only be sent once
        body: () => FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: name)}),
        timeout: _slow,
      ))
          .map;

  Future<Json> analyse(String id, Json post) async => (await _api.post('/cvs/$id/tailor/analyse', body: post)).map;

  Future<Json> review(String id, Json post, List<Json> changes, {String? claim}) async => (await _api
          .post('/cvs/$id/tailor/review', body: {...post, 'changes': changes, 'claim': ?claim}))
      .map;

  Future<Json> rewrite(String id, Json post, List<String> keywords, List<String> confirmed) async => (await _api.post(
        '/cvs/$id/tailor/ai',
        body: {...post, 'keywords': keywords, 'confirmedSkills': confirmed},
        timeout: _slow,
      ))
          .map;

  Future<String> apply(String id, Json post, List<Json> changes) async =>
      (await _api.post('/cvs/$id/tailor/apply', body: {...post, 'changes': changes})).map['id'] as String;
}

final cvRepositoryProvider = Provider<CvRepository>((ref) => CvRepository(ref.watch(apiClientProvider)));

CvRepository _repo(Ref ref) {
  ref.watch(authControllerProvider.select((s) => s is AuthSignedIn ? s.account.id : null));
  return ref.watch(cvRepositoryProvider);
}

final cvListProvider = FutureProvider.autoDispose<List<Json>>((ref) => _repo(ref).list());
final cvTemplatesProvider = FutureProvider.autoDispose<List<Json>>((ref) => _repo(ref).templates());
final cvHistoryProvider = FutureProvider.autoDispose<List<Json>>((ref) => _repo(ref).history());
final cvProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) => _repo(ref).get(id));
