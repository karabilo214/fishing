import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/auth_interceptor.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/core/network/request_destination.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// Typed wrapper over Dio: every error becomes an [AppFailure].
class ApiClient {
  const new(this.dio, {this._media});

  final Dio dio;
  final Dio? _media;
  Dio get media => _media ?? dio;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? query,
    String? accountId,
  }) => _send(
    () => dio.get<Map<String, dynamic>>(
      path,
      queryParameters: query,
      options: _options(null, accountId),
    ),
  );

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    String? idempotencyKey,
    String? accountId,
  }) => _send(
    () => dio.post<Map<String, dynamic>>(
      path,
      data: data,
      options: _options(idempotencyKey, accountId),
    ),
  );

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? data,
    String? idempotencyKey,
    String? accountId,
  }) => _send(
    () => dio.patch<Map<String, dynamic>>(
      path,
      data: data,
      options: _options(idempotencyKey, accountId),
    ),
  );

  Future<Map<String, dynamic>> delete(String path, {String? accountId}) =>
      _send(
        () => dio.delete<Map<String, dynamic>>(
          path,
          options: _options(null, accountId),
        ),
      );

  /// The server rejects a token that belongs to a different expected account.
  Options? _options(String? key, String? accountId) =>
      key == null && accountId == null
      ? null
      : Options(
          headers: {
            'Idempotency-Key': ?key,
            if (accountId != null)
              'X-Account-Scope': sha256
                  .convert(utf8.encode(accountId))
                  .toString(),
          },
        );

  Future<Map<String, dynamic>> _send(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      return (await request()).data ?? const {};
    } on Object catch (e) {
      throw toAppFailure(e);
    }
  }
}

/// Base options shared by the main and the refresh client.
BaseOptions apiBaseOptions(AppEnvironment environment) => BaseOptions(
  baseUrl: environment.apiBaseUrl,
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 20),
  headers: {'Accept': 'application/json'},
);

/// Adds a correlation id (X-Request-Id) to every request.
class RequestIdInterceptor extends Interceptor {
  const new([this._uuid = const Uuid()]);

  final Uuid _uuid;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers['X-Request-Id'] = 'm-${_uuid.v4()}';
    handler.next(options);
  }
}

ApiClient buildApiClient({
  required AppEnvironment environment,
  required TokenStore store,
  required SessionExpiredCallback onSessionExpired,
  HttpClientAdapter? adapter,
  int Function()? sessionEpoch,
}) {
  Dio create() {
    final dio = Dio(apiBaseOptions(environment));
    if (adapter != null) {
      dio.httpClientAdapter = adapter;
    }
    dio.interceptors
      ..add(
        RequestDestination(
          environment.apiBaseUrl,
          allowHttp: environment.env == AppEnv.dev,
        ),
      )
      ..add(const RequestIdInterceptor());
    return dio;
  }

  final refreshClient = create();
  final auth = AuthInterceptor(
    store: store,
    refreshClient: refreshClient,
    onSessionExpired: onSessionExpired,
    sessionEpoch: sessionEpoch,
  );
  Dio authenticated() => create()
    ..interceptors.add(InterceptorsWrapper(onRequest: auth.captureSession))
    ..interceptors.add(auth);

  return ApiClient(authenticated(), media: authenticated());
}

final tokenStoreProvider = Provider<TokenStore>(
  (ref) => const SecureTokenStore(),
);

/// Signals that the session ended on the server; the session controller
/// listens to it and shows the sign-in screen.
final sessionExpiredProvider = NotifierProvider<SessionExpiredSignal, int>(
  SessionExpiredSignal.new,
);

class SessionExpiredSignal extends Notifier<int> {
  @override
  int build() => 0;

  void fire() => state++;
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return buildApiClient(
    environment: ref.watch(appEnvironmentProvider),
    store: ref.watch(tokenStoreProvider),
    sessionEpoch: () => ref.read(sessionEpochProvider).value,
    onSessionExpired: () async =>
        ref.read(sessionExpiredProvider.notifier).fire(),
  );
});
