<?php

declare(strict_types=1);

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\DB;

require_once __DIR__ . '/helpers.php';

beforeEach(function (): void {
    $this->angler = User::factory()->create(['email' => 'angler@example.com']);
    User::factory()->create(['email' => 'pike@example.com']);
});

it('lists and searches app users', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::Support]));

    $this->getJson('/admin-api/v1/users')->assertOk()->assertJsonCount(2, 'data');
    $this->getJson('/admin-api/v1/users?q=PIKE')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.email', 'pike@example.com');
    $this->getJson('/admin-api/v1/users?q=' . $this->angler->id)->assertJsonPath('data.0.email', 'angler@example.com');
});

it('paginates users with a cursor', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::Support]));

    $first = $this->getJson('/admin-api/v1/users?per_page=1')->assertJsonCount(1, 'data');
    $second = $this->getJson('/admin-api/v1/users?per_page=1&cursor=' . $first->json('meta.next_cursor'))->assertJsonCount(1, 'data');

    expect($second->json('data.0.id'))->not->toBe($first->json('data.0.id'));
});

it('blocks a user, signs them out everywhere and records the reason', function (): void {
    $admin = makeAdmin([AdminRole::Moderator]);
    $session = $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])->json('data');
    adminSignIn($this, $admin);

    $this->postJson("/admin-api/v1/users/{$this->angler->id}/block", ['reason' => 'Spam in the gallery'])
        ->assertOk()
        ->assertJsonPath('data.active_devices', 0);

    expect($this->angler->fresh()?->isBlocked())->toBeTrue();
    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->assertUnauthorized();
    $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])
        ->assertForbidden()->assertJsonPath('code', 'auth_account_blocked');

    $log = DB::table('audit_logs')->where('action', 'admin.user.blocked')->sole();
    expect($log->actor_id)->toBe($admin->id)
        ->and($log->subject_id)->toBe($this->angler->id)
        ->and(json_decode($log->context, true))->toBe(['reason' => 'Spam in the gallery']);

    $this->postJson("/admin-api/v1/users/{$this->angler->id}/unblock")->assertOk()->assertJsonPath('data.blocked_at', null);
});

it('requires a reason to block', function (): void {
    adminSignIn($this, makeAdmin([AdminRole::Support]));

    $this->postJson("/admin-api/v1/users/{$this->angler->id}/block", [])->assertStatus(422)->assertJsonStructure(['errors' => ['reason']]);
});

it('enforces role permissions', function (AdminRole $role, string $method, string $uri, int $status): void {
    adminSignIn($this, makeAdmin([$role]));

    $this->json($method, str_replace('{user}', $this->angler->id, $uri), $method === 'POST' ? ['reason' => 'test reason'] : [])->assertStatus($status);
})->with([
    'finance views users' => [AdminRole::Finance, 'GET', '/admin-api/v1/users', 200],
    'finance cannot block' => [AdminRole::Finance, 'POST', '/admin-api/v1/users/{user}/block', 403],
    'support cannot see admins' => [AdminRole::Support, 'GET', '/admin-api/v1/admins', 403],
    'support cannot read the audit log' => [AdminRole::Support, 'GET', '/admin-api/v1/audit-logs', 403],
    'tech admin reads the audit log' => [AdminRole::TechnicalAdministrator, 'GET', '/admin-api/v1/audit-logs', 200],
    'tech admin cannot see users' => [AdminRole::TechnicalAdministrator, 'GET', '/admin-api/v1/users', 403],
    'data manager sees nothing yet' => [AdminRole::DataManager, 'GET', '/admin-api/v1/users', 403],
]);

it('records viewing a user (access to private data is audited)', function (): void {
    $admin = makeAdmin([AdminRole::Support]);
    adminSignIn($this, $admin);

    $this->getJson("/admin-api/v1/users/{$this->angler->id}")->assertOk()->assertJsonPath('data.sign_in_methods', ['password']);

    expect(DB::table('audit_logs')->where('action', 'admin.user.viewed')->where('actor_id', $admin->id)->exists())->toBeTrue();
});

it('filters the audit log', function (): void {
    adminSignIn($this, makeAdmin());
    $this->postJson("/admin-api/v1/users/{$this->angler->id}/block", ['reason' => 'abuse']);

    $this->getJson('/admin-api/v1/audit-logs?action=admin.user.')
        ->assertOk()
        ->assertJsonCount(1, 'data')
        ->assertJsonPath('data.0.action', 'admin.user.blocked')
        ->assertJsonPath('data.0.actor_type', 'AdminUser');
});
