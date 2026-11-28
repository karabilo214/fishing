<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain;

use App\Shared\Exceptions\ApiException;

/**
 * Error codes of the Auth module (see docs/API_CONTRACTS.md).
 */
enum AuthErrorCode: string
{
    case InvalidCredentials = 'auth_invalid_credentials';
    case AccountBlocked = 'auth_account_blocked';
    case EmailNotVerified = 'auth_email_not_verified';
    case EmailAlreadyVerified = 'auth_email_already_verified';
    case InvalidCode = 'auth_invalid_code';
    case CodeAttemptsExceeded = 'auth_code_attempts_exceeded';
    case InvalidRefreshToken = 'auth_invalid_refresh_token';
    case InvalidGoogleToken = 'auth_invalid_google_token';
    case GoogleNotConfigured = 'auth_google_not_configured';

    public function exception(?string $detail = null): ApiException
    {
        [$status, $title] = match ($this) {
            self::InvalidCredentials => [401, 'Invalid email or password'],
            self::AccountBlocked => [403, 'Account is blocked'],
            self::EmailNotVerified => [403, 'Email address is not verified'],
            self::EmailAlreadyVerified => [409, 'Email address is already verified'],
            self::InvalidCode => [422, 'Code is invalid or expired'],
            self::CodeAttemptsExceeded => [429, 'Too many attempts, request a new code'],
            self::InvalidRefreshToken => [401, 'Refresh token is invalid or expired'],
            self::InvalidGoogleToken => [401, 'Google sign-in token is invalid'],
            self::GoogleNotConfigured => [503, 'Google sign-in is not configured'],
        };

        return new ApiException($this->value, $status, $title, $detail);
    }
}
