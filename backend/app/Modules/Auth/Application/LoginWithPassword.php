<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Application\Data\DeviceInfo;
use App\Modules\Auth\Application\Data\IssuedSession;
use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Models\User;
use Illuminate\Contracts\Hashing\Hasher;

final readonly class LoginWithPassword
{
    public function __construct(
        private SessionManager $sessions,
        private Hasher $hasher,
        private AccountDeletion $deletion,
    ) {}

    public function __invoke(string $email, string $password, DeviceInfo $device): IssuedSession
    {
        $user = User::query()->where('email', mb_strtolower($email))->first();

        // Same response and comparable timing for an unknown email, a Google-only account and a wrong password.
        if ($user === null || $user->password === null) {
            $this->hasher->check($password, $this->hasher->make('timing-equaliser'));

            throw AuthErrorCode::InvalidCredentials->exception();
        }

        if (! $this->hasher->check($password, $user->password)) {
            throw AuthErrorCode::InvalidCredentials->exception();
        }

        if ($user->isBlocked()) {
            throw AuthErrorCode::AccountBlocked->exception();
        }

        $cancelled = $this->deletion->cancelIfPending($user);

        return $this->sessions->start($user, $device)->withDeletionCancelled($cancelled);
    }
}
