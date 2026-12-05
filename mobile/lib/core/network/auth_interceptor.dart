import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/problem_details.dart';

/// Called when the session can no longer be refreshed: the user must sign in.
typedef SessionExpiredCallback = Future<void> Function();

/// Adds the access token and keeps it fresh (docs/adr/0004-authentication.md).
///
/// [QueuedInterceptor] processes requests one at a time, so at most one
/// refresh runs: the server treats a parallel reuse of a refresh token as
/// theft and revokes the device.
class AuthInterceptor extends QueuedInterceptor {
  new({
    required this._store,
    required this._refreshClient,
    required this._onSessionExpired,
    this._clock = DateTime.now,
    this._sessionEpoch,
  });

  static const refreshPath = '/auth/token/refresh';
  static const _retriedKey = 'auth_retried';
  static const _epochKey = 'auth_epoch';
  static const _deviceKey = 'auth_device';

  final TokenStore _store;
  final Dio _refreshClient;
  final SessionExpiredCallback _onSessionExpired;
  final DateTime Function() _clock;
  final int Function()? _sessionEpoch;
  final _refreshes = <String, Future<SessionTokens?>>{};

  /// Capture the epoch before this request waits in the auth queue.
  void captureSession(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) {
    options.extra[_epochKey] = _sessionEpoch?.call();
    handler.next(options);
  }

  bool _sameEpoch(RequestOptions options) =>
      options.extra[_epochKey] == _sessionEpoch?.call();

  DioException _stale(RequestOptions options) => DioException(
    requestOptions: options,
    type: DioExceptionType.cancel,
    message: 'Authentication session changed.',
  );

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      var tokens = await _store.read();
      if (!_sameEpoch(options)) {
        handler.reject(_stale(options));
        return;
      }
      if (tokens != null && tokens.accessExpiresSoon(_clock())) {
        final device = tokens.deviceId;
        final refreshed = await _refreshOnce(tokens);
        tokens = await _store.read();
        if (!_sameEpoch(options) ||
            refreshed == null ||
            tokens?.deviceId != device) {
          handler.reject(_stale(options));
          return;
        }
      }
      options.headers.removeWhere(
        (name, _) => name.toLowerCase() == 'authorization',
      );
      options.extra[_deviceKey] = tokens?.deviceId;
      if (tokens != null) {
        options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
      }
      handler.next(options);
    } on Object catch (error, stack) {
      handler.reject(
        DioException(requestOptions: options, error: error, stackTrace: stack),
      );
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final sentAuth = options.headers['Authorization'];
    final device = options.extra[_deviceKey];

    if (err.response?.statusCode != 401 ||
        sentAuth is! String ||
        device is! String ||
        options.extra[_retriedKey] == true ||
        !_sameEpoch(options) ||
        options.cancelToken?.isCancelled == true ||
        options.data is Stream<Object?>) {
      handler.next(err);
      return;
    }

    try {
      var tokens = await _store.read();
      if (tokens == null || tokens.deviceId != device || !_sameEpoch(options)) {
        handler.next(err);
        return;
      }
      // A rotation can replace credentials without changing the device session.
      if (sentAuth == 'Bearer ${tokens.accessToken}') {
        if (await _refreshOnce(tokens) == null) {
          handler.next(err);
          return;
        }
        tokens = await _store.read();
      }
      if (tokens == null ||
          tokens.deviceId != device ||
          sentAuth == 'Bearer ${tokens.accessToken}' ||
          !_sameEpoch(options) ||
          options.cancelToken?.isCancelled == true) {
        handler.next(err);
        return;
      }
      final body = options.data;
      final retry = options.copyWith(
        headers: {
          ...options.headers,
          'Authorization': 'Bearer ${tokens.accessToken}',
        },
        extra: {...options.extra, _retriedKey: true},
        data: body is FormData ? body.clone() : body,
      );
      handler.resolve(await _refreshClient.fetch<dynamic>(retry));
    } on DioException catch (retryError) {
      handler.next(retryError);
    } on Object catch (error, stack) {
      handler.next(
        DioException(requestOptions: options, error: error, stackTrace: stack),
      );
    }
  }

  Future<SessionTokens?> _refreshOnce(SessionTokens current) =>
      _refreshes.putIfAbsent(
        current.refreshToken,
        () => _refresh(current).whenComplete(() {
          unawaited(_refreshes.remove(current.refreshToken));
        }),
      );

  Future<bool> _replace(
    SessionTokens expected,
    SessionTokens? next, {
    Future<void> Function()? onCommitted,
  }) async {
    final store = _store;
    if (store is ConditionalTokenStore) {
      return await (store as ConditionalTokenStore).replaceIfCurrent(
        expected,
        next,
        onCommitted: onCommitted,
      );
    }
    if ((await store.read())?.refreshToken != expected.refreshToken) {
      return false;
    }
    if (next == null) {
      await store.clear();
    } else {
      await store.write(next);
    }
    await onCommitted?.call();
    return true;
  }

  /// Exchanges the refresh token. Returns null when the session is over.
  Future<SessionTokens?> _refresh(SessionTokens current) async {
    try {
      final response = await _refreshClient.post<Map<String, dynamic>>(
        refreshPath,
        data: {'refresh_token': current.refreshToken},
      );
      final tokens = SessionTokens.fromJson(
        response.data!['data'] as Map<String, Object?>,
      );
      if (tokens.deviceId != current.deviceId) return null;
      return await _replace(current, tokens) ? tokens : null;
    } on DioException catch (e) {
      final failure = toAppFailure(e);

      // Offline: keep the session; the request fails and is retried later.
      if (failure is NetworkFailure) {
        return current;
      }

      if (failure is ApiFailure && failure.status == 401) {
        await _replace(current, null, onCommitted: _onSessionExpired);
      }

      return null;
    }
  }
}
