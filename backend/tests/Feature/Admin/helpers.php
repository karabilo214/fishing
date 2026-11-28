<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Admin\Domain\Models\AdminUser;
use Illuminate\Testing\TestResponse;
use PragmaRX\Google2FA\Google2FA;

const ADMIN_PASSWORD = 'correct-admin-password-1';

/**
 * @param  list<AdminRole>  $roles
 */
function makeAdmin(array $roles = [AdminRole::SuperAdmin], bool $withTwoFactor = true, string $email = 'boss@fishtactix.test'): AdminUser
{
    $admin = AdminUser::query()->create([
        'email' => $email,
        'name' => 'Boss',
        'password' => ADMIN_PASSWORD,
        'roles' => $roles,
    ]);

    if ($withTwoFactor) {
        $admin->two_factor_secret = app(Google2FA::class)->generateSecretKey(32);
        $admin->two_factor_confirmed_at = now();
        $admin->save();
    }

    return $admin;
}

/**
 * A valid TOTP code; $stepOffset lets a test produce a second, not-yet-used code.
 */
function totp(AdminUser $admin, int $stepOffset = 0): string
{
    $g = app(Google2FA::class);

    return $g->oathTotp((string) $admin->fresh()?->two_factor_secret, $g->getTimestamp() + $stepOffset);
}

/**
 * Full sign-in: password, then a TOTP code.
 */
function adminSignIn(object $test, AdminUser $admin, int $stepOffset = 0): TestResponse
{
    $test->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD])
        ->assertOk()
        ->assertJsonPath('data.next', 'two_factor');

    return $test->postJson('/admin-api/v1/auth/two-factor', ['code' => totp($admin, $stepOffset)]);
}
