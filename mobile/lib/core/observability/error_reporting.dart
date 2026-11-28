import 'dart:async';

import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Crash and error reporting (Sentry), see docs/MOBILE_ARCHITECTURE.md.
///
/// Off when the build has no `SENTRY_DSN` (local development, tests).
/// Private by Default: no screenshots, view hierarchy, user, request data,
/// printed output or tapped-widget breadcrumbs leave the device.
Future<void> runWithErrorReporting(
  AppEnvironment environment,
  FutureOr<void> Function() appRunner,
) async {
  if (!environment.errorReportingEnabled) {
    await appRunner();
    return;
  }

  await SentryFlutter.init(
    (options) => configureErrorReporting(options, environment),
    appRunner: appRunner,
  );
}

void configureErrorReporting(
  SentryFlutterOptions options,
  AppEnvironment environment,
) {
  options
    ..dsn = environment.sentryDsn
    ..environment = environment.env.name
    ..sendDefaultPii = false
    ..attachScreenshot = false
    ..attachViewHierarchy = false
    ..enablePrintBreadcrumbs = false
    ..enableUserInteractionBreadcrumbs = false
    ..enableUserInteractionTracing = false
    ..beforeSend = scrubEvent;
}

/// Last line of defence before an event leaves the device.
FutureOr<SentryEvent?> scrubEvent(SentryEvent event, Hint hint) {
  event
    ..user = null
    ..request = null
    ..serverName = null;
  return event;
}

/// Reports provider failures that are bugs. Expected failures ([AppFailure]:
/// no network, validation, server problem details) are part of normal
/// operation and are shown to the user instead.
final class ErrorReportingObserver extends ProviderObserver {
  const new();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error is AppFailure || !Sentry.isEnabled) {
      return;
    }
    unawaited(Sentry.captureException(error, stackTrace: stackTrace));
  }
}
