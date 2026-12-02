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
  });

  static const refreshPath = '/auth/token/refresh';
  static const _retriedKey = 'auth_retried';

  final TokenStore _store;
  final Dio _refreshClient;
  final SessionExpiredCallback _onSessionExpired;
  final DateTime Function() _clock;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    var tokens = await _store.read();

    if (tokens != null && tokens.accessExpiresSoon(_clock())) {
      tokens = await _refresh(tokens);
    }

    if (tokens != null) {
      options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    }

    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final sentAuth = options.headers['Authorization'] as String?;

    if (err.response?.statusCode != 401 ||
        sentAuth == null ||
        options.extra[_retriedKey] == true) {
      handler.next(err);
      return;
    }

    var tokens = await _store.read();

    // Another queued request may have refreshed already: only refresh if the
    // failed request used the current token.
    if (tokens != null && sentAuth == 'Bearer ${tokens.accessToken}') {
      tokens = await _refresh(tokens);
    }

    if (tokens == null) {
      handler.next(err);
      return;
    }

    options
      ..headers['Authorization'] = 'Bearer ${tokens.accessToken}'
      ..extra[_retriedKey] = true;

    try {
      handler.resolve(await _refreshClient.fetch<dynamic>(options));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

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
