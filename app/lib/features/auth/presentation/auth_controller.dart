import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/push/push_registration.dart';
import '../../../core/push/push_service.dart';
import '../../../core/storage/response_cache.dart';
import '../../../core/storage/token_store.dart';
import '../data/auth_repository.dart';
import '../domain/account.dart';

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Null until main() provides one (tests run without).
final responseCacheProvider = Provider<ResponseCache?>((ref) => null);

/// True after a request could not reach the server.
final offlineProvider = StateProvider<bool>((ref) => false);

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    baseUrl: AppConfig.apiBaseUrl,
    tokens: ref.watch(tokenStoreProvider),
    cache: ref.watch(responseCacheProvider),
  ),
);

final pushRegistrationProvider = Provider<PushRegistration>(
  (ref) => PushRegistration(ref.watch(apiClientProvider), ref.watch(pushServiceProvider)),
);

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(apiClientProvider)));

sealed class AuthState {
  const AuthState();
}

/// Checking the saved session.
class AuthStarting extends AuthState {
  const AuthStarting();
}

/// There is a saved session, but the server could not be reached to confirm it.
class AuthUnreachable extends AuthState {
  const AuthUnreachable(this.message);
  final String message;
}

class AuthSignedOut extends AuthState {
  const AuthSignedOut([this.notice]);
  final String? notice;
}

class AuthSignedIn extends AuthState {
  const AuthSignedIn(this.account);
  final Account account;
}

/// The email that is being verified, and the short-lived token that may set a new password.
class CodeFlow {
  const CodeFlow({required this.email, required this.type, this.recoveryToken});
  final String email;
  final CodeType type;
  final String? recoveryToken;
}

final codeFlowProvider = StateProvider<CodeFlow?>((ref) => null);

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);
  TokenStore get _tokens => ref.read(tokenStoreProvider);

  ResponseCache? get _cache => ref.read(responseCacheProvider);

  static const _accountKey = 'account';

  @override
  AuthState build() {
    final api = ref.watch(apiClientProvider);
    api.onReachability = (online) => ref.read(offlineProvider.notifier).state = !online;
    api.onSessionEnded = (message) {
      _cache?.clear();
      // the server cannot be told any more; a dead token is removed by the sender
      ref.read(pushRegistrationProvider).unregister(tellServer: false);
      state = AuthSignedOut(message);
    };
    Future.microtask(restore);
    return const AuthStarting();
  }

  /// Logs in on start-up when the saved refresh token is still good.
  Future<void> restore() async {
    state = const AuthStarting();
    final saved = await _tokens.read();
    if (saved == null) {
      state = const AuthSignedOut();
      return;
    }
    try {
      await _accept(await _repo.refresh(saved.refreshToken));
    } on ApiException catch (e) {
      if (e.endsSession) {
        await _tokens.clear();
        state = AuthSignedOut(e.message);
      } else {
        // with a saved copy of the account the learner can still read what was seen before
        final known = await _cache?.read(_accountKey);
        ref.read(offlineProvider.notifier).state = true;
        state = known == null ? AuthUnreachable(e.message) : AuthSignedIn(Account.fromJson(known));
      }
    }
  }

  Future<void> login(String email, String password) async => _accept(await _repo.login(email, password));

  /// Returns true when a code was emailed and must be entered.
  Future<bool> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
  }) async {
    final session = await _repo.register(email: email, password: password, firstName: firstName, lastName: lastName);
    if (session == null) {
      ref.read(codeFlowProvider.notifier).state = CodeFlow(email: email, type: CodeType.signup);
      return true;
    }
    await _tokens.write(session);
    state = AuthSignedIn(await _repo.me());
    return false;
  }

  Future<void> forgotPassword(String email) async {
    await _repo.forgotPassword(email);
    ref.read(codeFlowProvider.notifier).state = CodeFlow(email: email, type: CodeType.recovery);
  }

  Future<void> verifyCode(String code) async {
    final flow = ref.read(codeFlowProvider)!;
    final result = await _repo.verify(flow.email, code, flow.type);
    if (flow.type == CodeType.signup) {
      await _accept(result);
    } else {
      // A recovery code only allows setting a new password: it is not saved and does not log in.
      ref.read(codeFlowProvider.notifier).state =
          CodeFlow(email: flow.email, type: flow.type, recoveryToken: result.session.accessToken);
    }
  }

  Future<void> resetPassword(String password) async {
    final token = ref.read(codeFlowProvider)!.recoveryToken!;
    await _repo.resetPassword(token, password);
    ref.read(codeFlowProvider.notifier).state = null;
  }

  Future<String?> changePassword(String current, String next) async {
    final (session, message) = await _repo.changePassword(current, next);
    await _tokens.write(session);
    return message;
  }

  Future<void> logout() async {
    await ref.read(pushRegistrationProvider).unregister();
    try {
      await _repo.logout();
    } on ApiException {
      // offline or already ended: forgetting the tokens still logs this device out
    }
    await _tokens.clear();
    await _cache?.clear();
    ref.read(offlineProvider.notifier).state = false;
    state = const AuthSignedOut();
  }

  void accountChanged(Account account) {
    _cache?.write(_accountKey, account.toJson());
    state = AuthSignedIn(account);
  }

  Future<void> _accept(SignedIn result) async {
    await _tokens.write(result.session);
    // never show one learner what another one saw on this phone
    final known = await _cache?.read(_accountKey);
    if (known != null && known['id'] != result.account.id) await _cache?.clear();
    await _cache?.write(_accountKey, result.account.toJson());
    ref.read(offlineProvider.notifier).state = false;
    ref.read(codeFlowProvider.notifier).state = null;
    state = AuthSignedIn(result.account);
  }
}
