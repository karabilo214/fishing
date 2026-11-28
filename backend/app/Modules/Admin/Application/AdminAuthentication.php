<?php

declare(strict_types=1);

namespace App\Modules\Admin\Application;

use App\Modules\Admin\Domain\AdminErrorCode;
use App\Modules\Admin\Domain\Models\AdminUser;
use App\Shared\Contracts\Audit\AuditTrail;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Auth\Factory as AuthFactory;
use Illuminate\Contracts\Hashing\Hasher;
use Illuminate\Contracts\Session\Session;

/**
 * Two-step admin sign-in (ADR-0006): password, then a TOTP code. An admin without a
 * confirmed authenticator must enrol it before getting access.
 */
final readonly class AdminAuthentication
{
    public const string GUARD = 'admin';

    private const string PENDING_KEY = 'admin_login.pending';

    private const int PENDING_TTL_SECONDS = 300;

    public function __construct(
        private AuthFactory $auth,
        private Hasher $hasher,
        private TwoFactor $twoFactor,
        private AuditTrail $audit,
    ) {}

    /**
     * Step 1. Returns the next step: "two_factor" or "two_factor_setup".
     */
    public function attemptPassword(Session $session, string $email, string $password): string
    {
        $admin = AdminUser::query()->where('email', mb_strtolower($email))->first();

        // Same answer and comparable timing for an unknown email and a wrong password.
        if ($admin === null) {
            $this->hasher->check($password, $this->hasher->make('timing-equaliser'));

            throw AdminErrorCode::InvalidCredentials->exception();
        }

        if (! $this->hasher->check($password, $admin->password) || $admin->isDisabled()) {
            throw AdminErrorCode::InvalidCredentials->exception();
        }

        $session->regenerate();
        $session->put(self::PENDING_KEY, ['id' => $admin->id, 'at' => CarbonImmutable::now()->getTimestamp()]);

        return $admin->hasTwoFactor() ? 'two_factor' : 'two_factor_setup';
    }

    /**
     * Enrolment data for an admin without a confirmed authenticator.
     *
     * @return array{secret: string, otpauth_url: string}
     */
    public function setup(Session $session): array
    {
        $admin = $this->pending($session);

        if ($admin->hasTwoFactor()) {
            throw AdminErrorCode::TwoFactorRequired->exception();
        }

        return ['secret' => $this->twoFactor->ensureSecret($admin), 'otpauth_url' => $this->twoFactor->otpauthUrl($admin)];
    }

    /**
     * Step 2. Verifies the code (confirming the authenticator on first use) and signs in.
     */
    public function completeTwoFactor(Session $session, string $code): AdminUser
    {
        $admin = $this->pending($session);

        if (! $this->twoFactor->verify($admin, $code)) {
            $this->audit->record('admin.login.failed_two_factor', 'admin', $admin->id);

            throw AdminErrorCode::InvalidTwoFactorCode->exception();
        }

        if (! $admin->hasTwoFactor()) {
            $admin->two_factor_confirmed_at = CarbonImmutable::now();
        }
        $admin->last_login_at = CarbonImmutable::now();
        $admin->save();

        $session->forget(self::PENDING_KEY);
        $session->regenerate();
        $this->auth->guard(self::GUARD)->login($admin);
        $this->audit->record('admin.login', 'admin', $admin->id);

        return $admin;
    }

    public function logout(Session $session): void
    {
        $this->auth->guard(self::GUARD)->logout();
        $session->invalidate();
        $session->regenerateToken();
    }

    private function pending(Session $session): AdminUser
    {
        $pending = $session->get(self::PENDING_KEY);

        if (! is_array($pending) || ! is_string($pending['id'] ?? null) || ! is_int($pending['at'] ?? null)
            || CarbonImmutable::now()->getTimestamp() - $pending['at'] > self::PENDING_TTL_SECONDS) {
            throw AdminErrorCode::LoginExpired->exception();
        }

        $admin = AdminUser::query()->find($pending['id']);

        if ($admin === null || $admin->isDisabled()) {
            throw AdminErrorCode::LoginExpired->exception();
        }

        return $admin;
    }
}
