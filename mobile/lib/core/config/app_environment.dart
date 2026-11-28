import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Build-time configuration, passed with `--dart-define-from-file=config/<env>.json`.
///
/// Environments differ only by configuration, the application id is the same
/// (see docs/MOBILE_ARCHITECTURE.md).
enum AppEnv { dev, staging, prod }

class AppEnvironment {
  const new({required this.env, required this.apiBaseUrl});

  factory fromDefines() {
    const envName = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

    final env = AppEnv.values.firstWhere(
      (value) => value.name == envName,
      orElse: () => throw StateError('Unknown APP_ENV "$envName".'),
    );

    if (env != AppEnv.dev && apiBaseUrl.isEmpty) {
      throw StateError('API_BASE_URL must be set for the ${env.name} build.');
    }

    return AppEnvironment(env: env, apiBaseUrl: apiBaseUrl);
  }

  final AppEnv env;

  /// Base URL of the backend API including the version prefix,
  /// e.g. `https://host/api/v1`.
  final String apiBaseUrl;

  bool get isProduction => env == AppEnv.prod;
}

/// Overridden in `main()` with the real configuration
/// and in tests with a fake one.
final appEnvironmentProvider = Provider<AppEnvironment>(
  (ref) =>
      throw UnimplementedError('appEnvironmentProvider must be overridden'),
);
