import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/device/device_payload.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Result of a successful sign-in or registration.
class AuthResult {
  const new({
    required this.tokens,
    required this.account,
    this.deletionCancelled = false,
  });

  factory fromJson(Map<String, Object?> json) {
    final data = json['data']! as Map<String, Object?>;
    return AuthResult(
      tokens: SessionTokens.fromJson(data),
      account: Account.fromJson(data['user']! as Map<String, Object?>),
      deletionCancelled: (data['account_deletion_cancelled'] as bool?) ?? false,
    );
  }

  final SessionTokens tokens;
  final Account account;

  /// Signing in cancelled a pending account deletion (ADR-0005).
  final bool deletionCancelled;
}

/// Auth endpoints (docs/API_CONTRACTS.md, "Авторизация").
class AuthRepository {
  const new(this._api, this._device);

  final ApiClient _api;
  final Future<DevicePayload> Function() _device;

  Future<AuthResult> register({
    required String email,
    required String password,
    required String locale,
  }) async => AuthResult.fromJson(
    await _api.post(
      '/auth/register',
      data: {
        'email': email,
        'password': password,
        'locale': locale,
        'device': (await _device()).toJson(),
      },
    ),
  );

  Future<AuthResult> login({
    required String email,
    required String password,
  }) async => AuthResult.fromJson(
    await _api.post(
      '/auth/login',
      data: {
        'email': email,
        'password': password,
        'device': (await _device()).toJson(),
      },
    ),
  );

  Future<AuthResult> google({
    required String idToken,
    required String locale,
  }) async => AuthResult.fromJson(
    await _api.post(
      '/auth/google',
      data: {
        'id_token': idToken,
        'locale': locale,
        'device': (await _device()).toJson(),
      },
    ),
  );

  Future<Account> verifyEmail(String code) async {
    final response = await _api.post(
      '/auth/email/verify',
      data: {'code': code},
    );
    return Account.fromJson(response['data']! as Map<String, Object?>);
  }

  Future<void> resendCode() => _api.post('/auth/email/resend');

  Future<void> forgotPassword(String email) =>
      _api.post('/auth/password/forgot', data: {'email': email});

  Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
  }) => _api.post(
    '/auth/password/reset',
    data: {'email': email, 'code': code, 'password': password},
  );

  Future<void> logout() => _api.post('/auth/logout');

  /// Current account state from the server (GET /bootstrap).
  Future<Account> fetchAccount() async {
    final response = await _api.get('/bootstrap');
    final data = response['data']! as Map<String, Object?>;
    return Account.fromJson(data['account']! as Map<String, Object?>);
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(apiClientProvider),
    () => ref.read(devicePayloadProvider.future),
  ),
);
