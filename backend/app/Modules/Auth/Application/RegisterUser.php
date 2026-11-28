<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Application\Data\DeviceInfo;
use App\Modules\Auth\Application\Data\IssuedSession;
use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\User;
use Illuminate\Contracts\Events\Dispatcher;
use Illuminate\Database\ConnectionInterface;

/**
 * Email/password registration. The account can sign in at once, but every endpoint except
 * email verification requires a verified address (decision of 28.11.2026, ADR-0004).
 */
final readonly class RegisterUser
{
    public function __construct(
        private ConnectionInterface $db,
        private SessionManager $sessions,
        private CodeSender $codes,
        private Dispatcher $events,
    ) {}

    public function __invoke(string $email, string $password, string $locale, DeviceInfo $device): IssuedSession
    {
        return $this->db->transaction(function () use ($email, $password, $locale, $device): IssuedSession {
            $user = User::query()->create([
                'email' => mb_strtolower($email),
                'password' => $password,
                'locale' => $locale,
            ]);

            $this->codes->send($user, CodePurpose::VerifyEmail);
            $this->events->dispatch(new UserRegistered($user->id, $user->locale));

            return $this->sessions->start($user, $device);
        });
    }
}
