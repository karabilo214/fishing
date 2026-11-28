<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Application\Data\DeviceInfo;
use App\Modules\Auth\Application\Data\GoogleIdentity;
use App\Modules\Auth\Application\Data\IssuedSession;
use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Domain\Models\UserIdentity;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Events\Dispatcher;
use Illuminate\Database\ConnectionInterface;

/**
 * Google Sign-In with safe identity linking (spec §7, ADR-0004):
 *
 *  1. Known Google account → sign in.
 *  2. Account with the same email exists:
 *     - its email is verified → link Google to it;
 *     - its email is NOT verified → Google proves ownership of the address: the email becomes verified,
 *       the unproven password is removed and all its sessions are revoked (prevents pre-registration takeover).
 *  3. Otherwise → create a new verified account without a password.
 *
 * Tokens without a Google-verified email are rejected.
 */
final readonly class LoginWithGoogle
{
    public function __construct(
        private GoogleIdTokenVerifier $verifier,
        private SessionManager $sessions,
        private ConnectionInterface $db,
        private Dispatcher $events,
        private AccountDeletion $deletion,
    ) {}

    public function __invoke(string $idToken, string $locale, DeviceInfo $device): IssuedSession
    {
        $identity = $this->verifier->verify($idToken);

        if (! $identity->emailVerified) {
            throw AuthErrorCode::InvalidGoogleToken->exception('Google account email is not verified.');
        }

        $user = $this->db->transaction(fn(): User => $this->resolveUser($identity, $locale));

        if ($user->isBlocked()) {
            throw AuthErrorCode::AccountBlocked->exception();
        }

        $cancelled = $this->deletion->cancelIfPending($user);

        return $this->sessions->start($user, $device)->withDeletionCancelled($cancelled);
    }

    private function resolveUser(GoogleIdentity $identity, string $locale): User
    {
        $linked = UserIdentity::query()
            ->where('provider', UserIdentity::PROVIDER_GOOGLE)
            ->where('provider_user_id', $identity->subject)
            ->first();

        if ($linked !== null) {
            return $linked->user;
        }

        $email = mb_strtolower($identity->email);
        $user = User::query()->where('email', $email)->lockForUpdate()->first();

        if ($user === null) {
            $user = User::query()->create(['email' => $email, 'password' => null, 'locale' => $locale]);
            $user->email_verified_at = CarbonImmutable::now();
            $user->save();
            $this->events->dispatch(new UserRegistered($user->id, $user->locale));
        } elseif (! $user->hasVerifiedEmail()) {
            $this->sessions->revokeAll($user);
            $user->password = null;
            $user->email_verified_at = CarbonImmutable::now();
            $user->save();
        }

        $user->identities()->create([
            'provider' => UserIdentity::PROVIDER_GOOGLE,
            'provider_user_id' => $identity->subject,
            'email' => $email,
        ]);

        return $user;
    }
}
