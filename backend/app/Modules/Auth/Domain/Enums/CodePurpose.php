<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain\Enums;

enum CodePurpose: string
{
    case VerifyEmail = 'verify_email';
    case ResetPassword = 'reset_password';
    case DeleteAccount = 'delete_account';
}
