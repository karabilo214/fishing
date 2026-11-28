<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use Illuminate\Support\Facades\DB;
use PragmaRX\Google2FA\Google2FA;

require_once __DIR__ . '/helpers.php';

it('signs in with password and an authenticator code', function (): void {
    $admin = makeAdmin();

    adminSignIn($this, $admin)
        ->assertOk()
        ->assertJsonPath('data.email', 'boss@fishtactix.test')
        ->assertJsonPath('data.roles', ['super_admin'])
        ->assertJsonPath('data.two_factor_enabled', true);

    $this->getJson('/admin-api/v1/auth/me')->assertOk()->assertJsonPath('data.id', $admin->id);
    expect(DB::table('audit_logs')->where('action', 'admin.login')->where('actor_id', $admin->id)->exists())->toBeTrue();
});

it('requires enrolling an authenticator at the first sign-in', function (): void {
    $admin = makeAdmin(withTwoFactor: false);

    $this->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD])
        ->assertJsonPath('data.next', 'two_factor_setup');

    $setup = $this->getJson('/admin-api/v1/auth/two-factor/setup')->assertOk();
    expect($setup->json('data.otpauth_url'))->toStartWith('otpauth://totp/')
        ->and($setup->json('data.secret'))->toHaveLength(32);

    $code = app(Google2FA::class)->getCurrentOtp($setup->json('data.secret'));
    $this->postJson('/admin-api/v1/auth/two-factor', ['code' => $code])
        ->assertOk()
        ->assertJsonPath('data.two_factor_enabled', true);
});

it('gives no access after the password step alone', function (): void {
    $admin = makeAdmin();

    $this->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD]);

    $this->getJson('/admin-api/v1/auth/me')->assertUnauthorized()->assertJsonPath('code', 'unauthenticated');
});

it('rejects wrong passwords, unknown emails and disabled admins alike', function (): void {
    makeAdmin();
    makeAdmin(email: 'gone@fishtactix.test')->forceFill(['disabled_at' => now()])->save();

    foreach ([['boss@fishtactix.test', 'wrong'], ['nobody@fishtactix.test', ADMIN_PASSWORD], ['gone@fishtactix.test', ADMIN_PASSWORD]] as [$email, $password]) {
        $this->postJson('/admin-api/v1/auth/login', ['email' => $email, 'password' => $password])
            ->assertUnauthorized()
            ->assertJsonPath('code', 'admin_invalid_credentials');
    }
});

it('rejects a wrong code and a reused code', function (): void {
    $admin = makeAdmin();

    $this->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD]);
    $this->postJson('/admin-api/v1/auth/two-factor', ['code' => '000000'])
        ->assertStatus(422)
        ->assertJsonPath('code', 'admin_invalid_two_factor_code');

    $code = totp($admin);
    $this->postJson('/admin-api/v1/auth/two-factor', ['code' => $code])->assertOk();
    $this->postJson('/admin-api/v1/auth/logout')->assertNoContent();

    // The same code cannot be used again, even within its 30-second window.
    $this->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD]);
    $this->postJson('/admin-api/v1/auth/two-factor', ['code' => $code])->assertStatus(422);
});

it('expires an unfinished sign-in after five minutes', function (): void {
    $admin = makeAdmin();
    $this->postJson('/admin-api/v1/auth/login', ['email' => $admin->email, 'password' => ADMIN_PASSWORD]);

    $this->travel(6)->minutes();

    $this->postJson('/admin-api/v1/auth/two-factor', ['code' => totp($admin)])
        ->assertUnauthorized()
        ->assertJsonPath('code', 'admin_login_expired');
});

it('signs out', function (): void {
    adminSignIn($this, makeAdmin())->assertOk();

    $this->postJson('/admin-api/v1/auth/logout')->assertNoContent();

    $this->getJson('/admin-api/v1/auth/me')->assertUnauthorized();
});

it('throttles password guessing', function (): void {
    makeAdmin();

    foreach (range(1, 5) as $i) {
        $this->postJson('/admin-api/v1/auth/login', ['email' => 'boss@fishtactix.test', 'password' => 'wrong'])->assertUnauthorized();
    }

    $this->postJson('/admin-api/v1/auth/login', ['email' => 'boss@fishtactix.test', 'password' => 'wrong'])->assertStatus(429);
});

it('is not reachable with a mobile app token', function (): void {
    App\Modules\Auth\Domain\Models\User::factory()->create(['email' => 'angler@example.com']);
    $token = $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])->json('data.access_token');

    $this->getJson('/admin-api/v1/auth/me', bearer($token))->assertUnauthorized();
});

it('changes the password', function (): void {
    $admin = makeAdmin([AdminRole::Support]);
    adminSignIn($this, $admin);

    $this->postJson('/admin-api/v1/auth/password', ['current_password' => 'wrong', 'password' => 'Brand-new-password-42'])
        ->assertUnauthorized();
    $this->postJson('/admin-api/v1/auth/password', ['current_password' => ADMIN_PASSWORD, 'password' => 'Brand-new-password-42'])
        ->assertNoContent();

    expect(Hash::check('Brand-new-password-42', (string) $admin->fresh()?->password))->toBeTrue();
});
