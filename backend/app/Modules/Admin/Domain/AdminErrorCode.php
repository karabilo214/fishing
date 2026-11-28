<?php

declare(strict_types=1);

namespace App\Modules\Admin\Domain;

use App\Shared\Exceptions\ApiException;

enum AdminErrorCode: string
{
    case InvalidCredentials = 'admin_invalid_credentials';
    case TwoFactorRequired = 'admin_two_factor_required';
    case InvalidTwoFactorCode = 'admin_invalid_two_factor_code';
    case LoginExpired = 'admin_login_expired';
    case CannotChangeSelf = 'admin_cannot_change_self';

    public function exception(): ApiException
    {
        [$status, $title] = match ($this) {
            self::InvalidCredentials => [401, 'Invalid email or password'],
            self::TwoFactorRequired => [401, 'Two-factor authentication is required'],
            self::InvalidTwoFactorCode => [422, 'Invalid two-factor code'],
            self::LoginExpired => [401, 'Sign-in step expired, start again'],
            self::CannotChangeSelf => [409, 'You cannot disable yourself or remove your own Super Admin role'],
        };

        return new ApiException($this->value, $status, $title);
    }
}
