<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\User;
use Carbon\CarbonImmutable;

final readonly class EmailVerification
{
    public function __construct(
        private OneTimeCodes $codes,
        private CodeSender $sender,
    ) {}

    public function resend(User $user): void
    {
        if ($user->hasVerifiedEmail()) {
            throw AuthErrorCode::EmailAlreadyVerified->exception();
        }

        $this->sender->send($user, CodePurpose::VerifyEmail);
    }

    public function verify(User $user, string $code): void
    {
        if ($user->hasVerifiedEmail()) {
            return;
        }

        $this->codes->consume($user, CodePurpose::VerifyEmail, $code);

        $user->email_verified_at = CarbonImmutable::now();
        $user->save();
    }
}
