<?php

declare(strict_types=1);

namespace App\Modules\Admin\Application;

use App\Modules\Admin\Domain\Models\AdminUser;
use PragmaRX\Google2FA\Google2FA;

/**
 * TOTP (RFC 6238) for admin sign-in: 6 digits, 30-second steps, ±1 step tolerance,
 * each code accepted only once.
 */
final readonly class TwoFactor
{
    public const string ISSUER = 'FishTactix Admin';

    public function __construct(private Google2FA $google2fa) {}

    /**
     * Creates (once) the secret to be added to an authenticator app.
     */
    public function ensureSecret(AdminUser $admin): string
    {
        if ($admin->two_factor_secret === null) {
            $admin->two_factor_secret = $this->google2fa->generateSecretKey(32);
            $admin->save();
        }

        return $admin->two_factor_secret;
    }

    public function otpauthUrl(AdminUser $admin): string
    {
        return $this->google2fa->getQRCodeUrl(self::ISSUER, $admin->email, $this->ensureSecret($admin));
    }

    /**
     * Verifies the code and remembers its time step so it cannot be used twice.
     */
    public function verify(AdminUser $admin, string $code): bool
    {
        if ($admin->two_factor_secret === null || preg_match('/^\d{6}$/', $code) !== 1) {
            return false;
        }

        // With a previous timestep the library returns the accepted timestep (int) or false.
        // 0 ("nothing used yet") keeps that contract for the very first code too.
        $timestep = $this->google2fa->verifyKeyNewer(
            $admin->two_factor_secret,
            $code,
            $admin->two_factor_last_timestep ?? 0,
            1,
        );

        if (! is_int($timestep)) {
            return false;
        }

        $admin->two_factor_last_timestep = $timestep;
        $admin->save();

        return true;
    }
}
