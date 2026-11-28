import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Build-time configuration, passed with `--dart-define-from-file=config/<env>.json`.
///
/// Environments differ only by configuration, the application id is the same
/// (see docs/MOBILE_ARCHITECTURE.md).
enum AppEnv { dev, staging, prod }

class AppEnvironment {
  const new({
    required this.env,
    required this.apiBaseUrl,
    this.googleServerClientId = '',
  });

  factory fromDefines() {
    const envName = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const googleServerClientId = String.fromEnvironment(
      'GOOGLE_SERVER_CLIENT_ID',
    );

    final env = AppEnv.values.firstWhere(
      (value) => value.name == envName,
      orElse: () => throw StateError('Unknown APP_ENV "$envName".'),
    );

    if (env != AppEnv.dev && apiBaseUrl.isEmpty) {
      throw StateError('API_BASE_URL must be set for the ${env.name} build.');
    }

    return AppEnvironment(
      env: env,
      apiBaseUrl: apiBaseUrl,
      // Empty during analysis, set by --dart-define-from-file in builds.
      // ignore: avoid_redundant_argument_values
      googleServerClientId: googleServerClientId,
    );
  }

  final AppEnv env;

  /// Base URL of the backend API including the version prefix,
  /// e.g. `https://host/api/v1`.
  final String apiBaseUrl;

  /// Web OAuth client ID passed to Google Sign-In as serverClientId; the
  /// backend verifies ID tokens against it (docs/adr/0004-authentication.md).
  final String googleServerClientId;

  bool get isProduction => env == AppEnv.prod;
}

/// Overridden in `main()` with the real configuration
/// and in tests with a fake one.
final appEnvironmentProvider = Provider<AppEnvironment>(
  (ref) =>
      throw UnimplementedError('appEnvironmentProvider must be overridden'),
);
