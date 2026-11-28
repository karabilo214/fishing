<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Database\ConnectionInterface;

/**
 * Password recovery by a code sent to the email address (same UX as email verification).
 */
final readonly class PasswordReset
{
    public function __construct(
        private ConnectionInterface $db,
        private OneTimeCodes $codes,
        private CodeSender $sender,
        private SessionManager $sessions,
    ) {}

    /**
     * Always succeeds from the caller's point of view: does not reveal whether the email is registered.
     */
    public function request(string $email): void
    {
        $user = User::query()->where('email', mb_strtolower($email))->first();

        if ($user !== null && ! $user->isBlocked()) {
            $this->sender->send($user, CodePurpose::ResetPassword);
        }
    }

    /**
     * Sets the new password and signs the account out everywhere.
     */
    public function reset(string $email, string $code, string $password): void
    {
        $user = User::query()->where('email', mb_strtolower($email))->first();

        if ($user === null) {
            throw AuthErrorCode::InvalidCode->exception();
        }

        $this->codes->consume($user, CodePurpose::ResetPassword, $code);

        $this->db->transaction(function () use ($user, $password): void {
            $user->password = $password;
            // Receiving the code proves ownership of the address.
            $user->email_verified_at ??= CarbonImmutable::now();
            $user->save();

            $this->sessions->revokeAll($user);
        });
    }
}
