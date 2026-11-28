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
    this.sentryDsn = '',
  });

  factory fromDefines() {
    const envName = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const googleServerClientId = String.fromEnvironment(
      'GOOGLE_SERVER_CLIENT_ID',
    );
    const sentryDsn = String.fromEnvironment('SENTRY_DSN');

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
      // Not in the committed config: --dart-define=SENTRY_DSN=...
      // ignore: avoid_redundant_argument_values
      sentryDsn: sentryDsn,
    );
  }

  final AppEnv env;

  /// Base URL of the backend API including the version prefix,
  /// e.g. `https://host/api/v1`.
  final String apiBaseUrl;

  /// Web OAuth client ID passed to Google Sign-In as serverClientId; the
  /// backend verifies ID tokens against it (docs/adr/0004-authentication.md).
  final String googleServerClientId;

  /// Sentry DSN; empty disables error reporting. Kept out of the public
  /// repository and passed by the release build.
  final String sentryDsn;

  bool get isProduction => env == AppEnv.prod;

  bool get errorReportingEnabled => sentryDsn.isNotEmpty;
}

/// Overridden in `main()` with the real configuration
/// and in tests with a fake one.
final appEnvironmentProvider = Provider<AppEnvironment>(
  (ref) =>
      throw UnimplementedError('appEnvironmentProvider must be overridden'),
);
