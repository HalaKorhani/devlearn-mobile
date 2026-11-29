import 'dart:async';

import 'package:dio/dio.dart';

import '../storage/response_cache.dart';
import '../storage/token_store.dart';
import 'api_exception.dart';

/// The one way the app talks to the server. It adds the access token, renews it once on a 401
/// and retries, unwraps the { success, data, message, errors } envelope and turns failures into
/// [ApiException].
class ApiClient {
  ApiClient({required String baseUrl, required this.tokens, HttpClientAdapter? adapter, this.cache})
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          contentType: Headers.jsonContentType,
        )) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
  }

  final Dio _dio;
  final TokenStore tokens;

  /// Where readable answers are kept for when there is no connection.
  final ResponseCache? cache;

  /// Told whether the last request reached the server.
  void Function(bool online)? onReachability;

  /// Called when the session cannot be renewed: the app goes back to the login screen.
  void Function(String message)? onSessionEnded;

  Future<Session>? _refreshing;

  Future<ApiResult> get(String path) async {
    final store = isCacheable(path) ? cache : null;
    try {
      final result = await _send('GET', path);
      onReachability?.call(true);
      await store?.write(path, {'data': result.data, 'message': result.message});
      return result;
    } on ApiException catch (e) {
      // only when the server was not reached: a refusal must never be hidden behind an old copy
      if (e.status != null) rethrow;
      onReachability?.call(false);
      final saved = await store?.read(path);
      if (saved == null) rethrow;
      return ApiResult(saved['data'], saved['message'] as String?);
    }
  }

  /// [timeout] is for slow answers (the AI tutor); other requests keep the default.
  Future<ApiResult> post(String path, {Object? body, bool public = false, String? token, Duration? timeout}) =>
      _send('POST', path, body: body, public: public, token: token, timeout: timeout);

  Future<ApiResult> patch(String path, {Object? body}) => _send('PATCH', path, body: body);

  Future<ApiResult> put(String path, {Object? body, Duration? timeout}) =>
      _send('PUT', path, body: body, timeout: timeout);

  Future<ApiResult> delete(String path, {Object? body}) => _send('DELETE', path, body: body);

  /// [public] sends no token. [token] sends this one instead of the stored session's (password reset).
  Future<ApiResult> _send(String method, String path,
      {Object? body, bool public = false, String? token, Duration? timeout}) async {
    final stored = public || token != null ? null : await tokens.read();
    try {
      return await _request(method, path, body, token ?? stored?.accessToken, timeout);
    } on DioException catch (e) {
      if (e.response?.statusCode != 401 || stored == null) throw ApiException.from(e);
      final session = await _renew(stored);
      try {
        return await _request(method, path, body, session.accessToken, timeout);
      } on DioException catch (again) {
        final error = ApiException.from(again);
        if (again.response?.statusCode == 401) await _end(error.message);
        throw error;
      }
    }
  }

  /// A [body] that is a function is built for each attempt (an upload form can only be sent once).
  Future<ApiResult> _request(String method, String path, Object? body, String? token, [Duration? timeout]) async {
    final res = await _dio.request<Map<String, dynamic>>(
      path,
      data: body is Object? Function() ? body() : body,
      options: Options(
        method: method,
        receiveTimeout: timeout,
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ),
    );
    return ApiResult(res.data?['data'], res.data?['message'] as String?);
  }

  /// Refresh tokens work once, so requests that fail together must share a single renewal.
  Future<Session> _renew(Session used) async {
    final current = await tokens.read();
    if (current == null) throw const ApiException('Please log in again.', status: 401);
    if (current.accessToken != used.accessToken) return current; // renewed while we were waiting
    return _refreshing ??= _refresh(current.refreshToken).whenComplete(() => _refreshing = null);
  }

  Future<Session> _refresh(String refreshToken) async {
    try {
      final result = await _request('POST', '/auth/refresh', {'refreshToken': refreshToken}, null);
      final session = Session.fromJson((result.data as Map<String, dynamic>)['session'] as Map<String, dynamic>);
      await tokens.write(session);
      return session;
    } on DioException catch (e) {
      final error = ApiException.from(e);
      // a dropped connection must not log the learner out
      if (error.endsSession) await _end(error.message);
      throw error;
    }
  }

  Future<void> _end(String message) async {
    await tokens.clear();
    onSessionEnded?.call(message);
  }
}

class ApiResult {
  const ApiResult(this.data, this.message);

  final Object? data;
  final String? message;

  Map<String, dynamic> get map => data as Map<String, dynamic>;
}
