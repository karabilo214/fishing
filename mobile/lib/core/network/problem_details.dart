import 'package:dio/dio.dart';
import 'package:fishtactix/core/network/app_failure.dart';

/// Converts any Dio error into an [AppFailure].
AppFailure toAppFailure(Object error) {
  if (error is AppFailure) {
    return error;
  }

  if (error is! DioException) {
    return UnexpectedFailure(error);
  }

  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const NetworkFailure(timeout: true);
    case DioExceptionType.connectionError:
      return const NetworkFailure(timeout: false);
    case DioExceptionType.badResponse:
      return _fromResponse(error.response!);
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      return UnexpectedFailure(error);
  }
}

ApiFailure _fromResponse(Response<dynamic> response) {
  final data = response.data;
  final status = response.statusCode ?? 0;
  final requestId = response.headers.value('x-request-id');

  if (data is Map<String, dynamic> && data['code'] is String) {
    final rawErrors = data['errors'];
    final errors = <String, List<String>>{};

    if (rawErrors is Map<String, dynamic>) {
      for (final MapEntry(:key, :value) in rawErrors.entries) {
        if (value is List) {
          errors[key] = value.whereType<String>().toList();
        }
      }
    }

    return ApiFailure(
      status: status,
      code: data['code'] as String,
      title: (data['title'] as String?) ?? '',
      errors: errors,
      requestId: requestId,
    );
  }

  // Not a problem-details body (e.g. a proxy error page).
  return ApiFailure(
    status: status,
    code: status >= 500 ? 'internal_error' : 'bad_request',
    title: 'HTTP $status',
    requestId: requestId,
  );
}
