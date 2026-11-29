import 'package:dio/dio.dart';

/// An error with a message that can be shown to the learner as it is.
class ApiException implements Exception {
  const ApiException(this.message, {this.status});

  factory ApiException.from(DioException e) {
    final status = e.response?.statusCode;
    final body = e.response?.data;
    if (body is Map && body['message'] is String) {
      return ApiException(body['message'] as String, status: status);
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException('The server took too long to answer. Please try again.');
      case DioExceptionType.connectionError:
        return const ApiException('No connection. Check your internet and try again.');
      default:
        return ApiException('Something went wrong. Please try again.', status: status);
    }
  }

  final String message;

  /// The HTTP status, or null when the server was not reached.
  final int? status;

  /// The server says this login is over (as opposed to being unreachable).
  bool get endsSession => status == 401 || status == 403;

  @override
  String toString() => message;
}
