import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Session {
  const Session({required this.accessToken, required this.refreshToken});

  factory Session.fromJson(Map<String, dynamic> json) => Session(
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String,
      );

  final String accessToken;
  final String refreshToken;
}

abstract class TokenStore {
  Future<Session?> read();
  Future<void> write(Session session);
  Future<void> clear();
}

/// Tokens live in the Android Keystore / iOS Keychain, never in plain preferences.
class SecureTokenStore implements TokenStore {
  static const _storage = FlutterSecureStorage();
  static const _access = 'access_token';
  static const _refresh = 'refresh_token';

  @override
  Future<Session?> read() async {
    try {
      final access = await _storage.read(key: _access);
      final refresh = await _storage.read(key: _refresh);
      if (access == null || refresh == null) return null;
      return Session(accessToken: access, refreshToken: refresh);
    } catch (_) {
      // unreadable storage (for example after a device restore): start logged out
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(Session session) async {
    await _storage.write(key: _access, value: session.accessToken);
    await _storage.write(key: _refresh, value: session.refreshToken);
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _access);
      await _storage.delete(key: _refresh);
    } catch (_) {
      // nothing left to remove
    }
  }
}
