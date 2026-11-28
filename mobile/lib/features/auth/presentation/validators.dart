import 'package:fishtactix/l10n/generated/app_localizations.dart';

/// Client-side checks mirroring the server rules (ADR-0004), so most
/// mistakes are caught without a request.
abstract final class AuthValidators {
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? email(AppLocalizations l10n, String? value) =>
      _email.hasMatch((value ?? '').trim()) ? null : l10n.emailInvalid;

  static String? newPassword(AppLocalizations l10n, String? value) =>
      (value ?? '').length >= 8 ? null : l10n.passwordTooShort;

  static String? code(AppLocalizations l10n, String? value) =>
      RegExp(r'^\d{6}$').hasMatch(value ?? '') ? null : l10n.codeInvalidFormat;
}
