import '../../../core/network/api_client.dart';
import '../../../core/storage/token_store.dart';
import '../domain/account.dart';

/// Which emailed code is being entered.
enum CodeType { signup, recovery }

class SignedIn {
  const SignedIn(this.session, this.account);

  factory SignedIn.fromJson(Map<String, dynamic> json) => SignedIn(
        Session.fromJson(json['session'] as Map<String, dynamic>),
        Account.fromJson(json['user'] as Map<String, dynamic>),
      );

  final Session session;
  final Account account;
}

class AuthRepository {
  AuthRepository(this._api);

  final ApiClient _api;

  Future<SignedIn> login(String email, String password) async {
    final res = await _api.post('/auth/login', public: true, body: {'email': email, 'password': password});
    return SignedIn.fromJson(res.map);
  }

  /// Returns the session when no emailed code is needed, otherwise null.
  Future<Session?> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
  }) async {
    final res = await _api.post('/auth/register',
        public: true,
        body: {'email': email, 'password': password, 'firstName': firstName, 'lastName': lastName});
    final session = res.map['session'] as Map<String, dynamic>?;
    return session == null ? null : Session.fromJson(session);
  }

  Future<SignedIn> verify(String email, String code, CodeType type) async {
    final res = await _api.post('/auth/verify', public: true, body: {'email': email, 'code': code, 'type': type.name});
    return SignedIn.fromJson(res.map);
  }

  Future<void> resend(String email, CodeType type) =>
      _api.post('/auth/resend', public: true, body: {'email': email, 'type': type.name});

  Future<void> forgotPassword(String email) =>
      _api.post('/auth/forgot-password', public: true, body: {'email': email});

  Future<void> resetPassword(String recoveryToken, String password) =>
      _api.post('/auth/reset-password', token: recoveryToken, body: {'password': password});

  Future<SignedIn> refresh(String refreshToken) async {
    final res = await _api.post('/auth/refresh', public: true, body: {'refreshToken': refreshToken});
    return SignedIn.fromJson(res.map);
  }

  Future<Account> me() async => Account.fromJson((await _api.get('/auth/me')).map);

  Future<void> logout() => _api.post('/auth/logout', body: {'scope': 'local'});

  Future<String?> signOutOthers() async =>
      (await _api.post('/auth/logout', body: {'scope': 'others'})).message;

  /// Returns the new session for this device and the server's message.
  Future<(Session, String?)> changePassword(String current, String next) async {
    final res = await _api.post('/auth/change-password', body: {'currentPassword': current, 'newPassword': next});
    return (Session.fromJson(res.map['session'] as Map<String, dynamic>), res.message);
  }
}
