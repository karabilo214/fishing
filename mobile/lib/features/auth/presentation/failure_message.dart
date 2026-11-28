import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';

/// Localised text for a failure, chosen by its stable code
/// (docs/API_CONTRACTS.md). Server titles are never shown to users.
String failureMessage(AppLocalizations l10n, Object error) => switch (error) {
  NetworkFailure() => l10n.errorNetwork,
  ApiFailure(code: 'auth_invalid_credentials') => l10n.errorInvalidCredentials,
  ApiFailure(code: 'auth_invalid_code') => l10n.errorInvalidCode,
  ApiFailure(code: 'auth_code_attempts_exceeded') => l10n.errorCodeAttempts,
  ApiFailure(code: 'auth_account_blocked') => l10n.errorAccountBlocked,
  ApiFailure(code: 'too_many_requests') => l10n.errorTooManyRequests,
  ApiFailure(code: 'auth_google_not_configured') => l10n.errorGoogleUnavailable,
  ApiFailure(code: 'auth_invalid_google_token') => l10n.errorGoogleFailed,
  _ => l10n.errorUnknown,
};
