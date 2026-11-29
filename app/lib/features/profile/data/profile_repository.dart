import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/profile.dart';

class ProfileRepository {
  ProfileRepository(this._api);

  final ApiClient _api;

  Future<Profile> load() async =>
      Profile.fromJson((await _api.get('/profile')).map['profile'] as Map<String, dynamic>);

  Future<(Profile, String?)> save(Profile p) async {
    final res = await _api.patch('/profile', body: p.toUpdate());
    return (Profile.fromJson(res.map), res.message);
  }
}

final profileRepositoryProvider =
    Provider<ProfileRepository>((ref) => ProfileRepository(ref.watch(apiClientProvider)));

final profileProvider = FutureProvider.autoDispose<Profile>((ref) {
  // reload for whoever is logged in now
  ref.watch(authControllerProvider.select((s) => s is AuthSignedIn ? s.account.id : null));
  return ref.watch(profileRepositoryProvider).load();
});
