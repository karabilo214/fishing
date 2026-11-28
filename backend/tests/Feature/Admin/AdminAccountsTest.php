<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Admin\Domain\Models\AdminUser;
use Illuminate\Support\Facades\Artisan;

require_once __DIR__ . '/helpers.php';

it('lets a Super Admin create and manage admins', function (): void {
    adminSignIn($this, makeAdmin());

    $created = $this->postJson('/admin-api/v1/admins', [
        'email' => 'Support@FishTactix.test',
        'name' => 'Support',
        'password' => 'Support-initial-password-7',
        'roles' => ['support', 'finance'],
    ])->assertCreated()
        ->assertJsonPath('data.email', 'support@fishtactix.test')
        ->assertJsonPath('data.two_factor_enabled', false);

    $id = $created->json('data.id');

    $this->patchJson("/admin-api/v1/admins/{$id}", ['roles' => ['moderator'], 'disabled' => true])
        ->assertOk()
        ->assertJsonPath('data.roles', ['moderator'])
        ->assertJsonPath('data.disabled', true);
});

it('prevents a Super Admin from locking themselves out', function (array $change): void {
    $admin = makeAdmin();
    adminSignIn($this, $admin);

    $this->patchJson("/admin-api/v1/admins/{$admin->id}", $change)
        ->assertStatus(409)
        ->assertJsonPath('code', 'admin_cannot_change_self');
})->with([
    'disable self' => [['disabled' => true]],
    'drop own super admin role' => [['roles' => ['support']]],
]);

it('resets two-factor authentication of another admin', function (): void {
    adminSignIn($this, makeAdmin());
    $other = makeAdmin([AdminRole::Support], email: 'other@fishtactix.test');

    $this->postJson("/admin-api/v1/admins/{$other->id}/reset-two-factor")
        ->assertOk()
        ->assertJsonPath('data.two_factor_enabled', false);

    expect($other->fresh()?->two_factor_secret)->toBeNull();
});

it('creates the first Super Admin from the console', function (): void {
    expect(Artisan::call('admin:create', ['email' => 'Owner@FishTactix.test', 'name' => 'Owner']))->toBe(0);

    $admin = AdminUser::query()->sole();
    expect($admin->email)->toBe('owner@fishtactix.test')
        ->and($admin->hasRole(AdminRole::SuperAdmin))->toBeTrue()
        ->and($admin->hasTwoFactor())->toBeFalse()
        ->and(Artisan::output())->toContain('One-time password:');
});

it('resets two-factor authentication from the console', function (): void {
    $admin = makeAdmin();

    expect(Artisan::call('admin:reset-2fa', ['email' => $admin->email]))->toBe(0)
        ->and($admin->fresh()?->hasTwoFactor())->toBeFalse();
});
