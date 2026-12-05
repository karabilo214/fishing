import 'package:dio/dio.dart';

bool _httpDestination(Uri uri) =>
    (uri.scheme == 'https' || uri.scheme == 'http') &&
    uri.hasAuthority &&
    uri.host.isNotEmpty &&
    !uri.authority.contains('@');

bool _sameOrigin(Uri a, Uri b) =>
    a.scheme == b.scheme && a.host == b.host && a.port == b.port;

/// Protects the transport itself, including direct Dio calls and retries.
class RequestDestination extends Interceptor {
  new(String apiBaseUrl, {this.public = false, this.allowHttp = false})
    : _api = Uri.tryParse(apiBaseUrl);

  final Uri? _api;
  final bool public;
  final bool allowHttp;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    var admitted = false;
    try {
      final destination = options.uri;
      final api = _api;
      final ownApi =
          api != null && _httpDestination(api) && _sameOrigin(api, destination);
      admitted =
          _httpDestination(destination) &&
          (ownApi || public) &&
          (destination.scheme == 'https' || (ownApi && allowHttp));
    } on FormatException {
      // An invalid destination must never reach the transport.
    }
    if (!admitted) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          message: 'Request destination is not permitted.',
        ),
      );
      return;
    }
    // Redirects handled by the adapter would bypass this interceptor.
    options.followRedirects = false;
    if (public) {
      options.headers.clear();
    }
    handler.next(options);
  }
}
