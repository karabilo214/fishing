import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

typedef Responder = FutureOr<ResponseBody> Function(RequestOptions options);

/// Scriptable HTTP adapter: routes "METHOD /path" to a responder and records
/// every request.
class FakeAdapter implements HttpClientAdapter {
  final Map<String, Responder> routes = {};
  final List<RequestOptions> requests = [];

  void on(String method, String path, Responder responder) =>
      routes['$method $path'] = responder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final responder = routes['${options.method} ${options.path}'];
    if (responder == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no route',
      );
    }
    await requestStream?.drain<void>();
    await Future<void>.delayed(Duration.zero);
    return await responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int status, Object body, {Map<String, String>? headers}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        for (final MapEntry(:key, :value) in (headers ?? {}).entries)
          key: [value],
      },
    );

Map<String, Object?> tokensJson(String access, String refresh) => {
  'access_token': access,
  'access_token_expires_at': DateTime.now()
      .toUtc()
      .add(const Duration(minutes: 30))
      .toIso8601String(),
  'refresh_token': refresh,
  'refresh_token_expires_at': DateTime.now()
      .toUtc()
      .add(const Duration(days: 60))
      .toIso8601String(),
  'device_id': 'device-1',
};
