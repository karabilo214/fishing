/// Errors the app shows or reacts to. Network and server errors are converted
/// into these types at the API client boundary (docs/API_CONTRACTS.md).
sealed class AppFailure implements Exception {
  const new();
}

/// The server answered with RFC 9457 problem details.
final class ApiFailure extends AppFailure {
  const new({
    required this.status,
    required this.code,
    required this.title,
    this.errors = const {},
    this.requestId,
  });

  final int status;

  /// Stable machine-readable code (e.g. `auth_invalid_code`); used to pick a
  /// localised message.
  final String code;

  /// English summary for logs; never shown to the user.
  final String title;

  /// Field validation errors (`validation_failed` only).
  final Map<String, List<String>> errors;

  /// Correlation id, useful for support requests.
  final String? requestId;

  bool get isValidation => code == 'validation_failed';

  @override
  String toString() => 'ApiFailure($status $code, request $requestId)';
}

/// No connection, DNS failure or timeout: the request may be retried later.
final class NetworkFailure extends AppFailure {
  const new({required this.timeout});

  final bool timeout;

  @override
  String toString() => 'NetworkFailure(timeout: $timeout)';
}

/// Anything else (malformed response, programming error).
final class UnexpectedFailure extends AppFailure {
  const new(this.cause);

  final Object cause;

  @override
  String toString() => 'UnexpectedFailure($cause)';
}
