import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/observability/error_reporting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  const environment = AppEnvironment(
    env: AppEnv.staging,
    apiBaseUrl: 'https://api.test/api/v1',
    sentryDsn: 'https://key@o1.ingest.sentry.io/1',
  );

  test('error reporting is off without a DSN', () {
    const dev = AppEnvironment(env: AppEnv.dev, apiBaseUrl: '');
    expect(dev.errorReportingEnabled, isFalse);
    expect(environment.errorReportingEnabled, isTrue);
  });

  test('options never collect personal data', () {
    final options = SentryFlutterOptions();
    configureErrorReporting(options, environment);

    expect(options.dsn, environment.sentryDsn);
    expect(options.environment, 'staging');
    expect(options.sendDefaultPii, isFalse);
    expect(options.attachScreenshot, isFalse);
    expect(options.attachViewHierarchy, isFalse);
    expect(options.enablePrintBreadcrumbs, isFalse);
    expect(options.enableUserInteractionBreadcrumbs, isFalse);
    expect(options.beforeSend, isNotNull);
  });

  test('events lose user, request and server name', () async {
    final event = SentryEvent(
      user: SentryUser(id: '1', email: 'a@example.com', ipAddress: '1.2.3.4'),
      request: SentryRequest(url: 'https://api.test/x?lat=1'),
      serverName: 'Pixel of Alex',
    );

    final result = await scrubEvent(event, Hint());

    expect(result!.user, isNull);
    expect(result.request, isNull);
    expect(result.serverName, isNull);
  });
}
