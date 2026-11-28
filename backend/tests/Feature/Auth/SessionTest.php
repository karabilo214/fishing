<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\Device;
use App\Modules\Auth\Domain\Models\User;

beforeEach(function (): void {
    $this->user = User::factory()->create(['email' => 'angler@example.com']);
    $this->login = fn(string $name = 'Pixel 9') => $this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device($name),
    ])->json('data');
});

it('authenticates requests with the access token', function (): void {
    $session = ($this->login)();

    $this->getJson('/api/v1/auth/devices', bearer($session['access_token']))->assertOk();
    $this->getJson('/api/v1/auth/devices')->assertUnauthorized()->assertJsonPath('code', 'unauthenticated');
});

it('expires access tokens after their lifetime', function (): void {
    $session = ($this->login)();

    $this->travel(31)->minutes();

    $this->getJson('/api/v1/auth/devices', bearer($session['access_token']))->assertUnauthorized();
});

it('rotates the refresh token and issues a new token pair', function (): void {
    $session = ($this->login)();

    $refreshed = $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])
        ->assertOk()
        ->json('data');

    expect($refreshed['refresh_token'])->not->toBe($session['refresh_token'])
        ->and($refreshed['access_token'])->not->toBe($session['access_token'])
        ->and($refreshed['device_id'])->toBe($session['device_id']);

    $this->getJson('/api/v1/auth/devices', bearer($refreshed['access_token']))->assertOk();
});

it('keeps the session alive while it is used and ends it after 60 days of inactivity', function (): void {
    $session = ($this->login)();

    $this->travel(59)->days();
    $session = $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->assertOk()->json('data');

    $this->travel(59)->days();
    $session = $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->assertOk()->json('data');

    $this->travel(61)->days();
    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])
        ->assertUnauthorized()
        ->assertJsonPath('code', 'auth_invalid_refresh_token');
});

it('tolerates a parallel duplicate refresh without signing the device out', function (): void {
    $session = ($this->login)();
    $refreshed = $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->json('data');

    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->assertUnauthorized();

    $this->getJson('/api/v1/auth/devices', bearer($refreshed['access_token']))->assertOk();
});

it('revokes the device when an old refresh token is replayed later (token theft)', function (): void {
    $session = ($this->login)();
    $refreshed = $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->json('data');

    $this->travel(1)->minutes();

    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $session['refresh_token']])->assertUnauthorized();

    expect(Device::query()->findOrFail($session['device_id'])->isRevoked())->toBeTrue();
    $this->getJson('/api/v1/auth/devices', bearer($refreshed['access_token']))->assertUnauthorized();
    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $refreshed['refresh_token']])->assertUnauthorized();
});

it('signs out the current device only', function (): void {
    $phone = ($this->login)('Phone');
    $tablet = ($this->login)('Tablet');

    $this->postJson('/api/v1/auth/logout', [], bearer($phone['access_token']))->assertNoContent();

    $this->getJson('/api/v1/auth/devices', bearer($phone['access_token']))->assertUnauthorized();
    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $phone['refresh_token']])->assertUnauthorized();
    $this->getJson('/api/v1/auth/devices', bearer($tablet['access_token']))->assertOk();
});

it('lists active devices and revokes another one', function (): void {
    $phone = ($this->login)('Phone');
    $tablet = ($this->login)('Tablet');

    $this->getJson('/api/v1/auth/devices', bearer($phone['access_token']))
        ->assertOk()
        ->assertJsonCount(2, 'data')
        ->assertJsonFragment(['name' => 'Phone', 'current' => true])
        ->assertJsonFragment(['name' => 'Tablet', 'current' => false]);

    $this->deleteJson('/api/v1/auth/devices/' . $tablet['device_id'], [], bearer($phone['access_token']))->assertNoContent();

    $this->getJson('/api/v1/auth/devices', bearer($tablet['access_token']))->assertUnauthorized();
});

it('does not reveal or revoke devices of another account (AC-008)', function (): void {
    $mine = ($this->login)();
    User::factory()->create(['email' => 'other@example.com']);
    $other = $this->postJson('/api/v1/auth/login', ['email' => 'other@example.com', 'password' => 'password', 'device' => device()])->json('data');

    $this->deleteJson('/api/v1/auth/devices/' . $other['device_id'], [], bearer($mine['access_token']))
        ->assertNotFound()
        ->assertJsonPath('code', 'not_found');

    $this->getJson('/api/v1/auth/devices', bearer($other['access_token']))->assertOk();
});
