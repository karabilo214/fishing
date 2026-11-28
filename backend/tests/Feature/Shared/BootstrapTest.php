<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Laravel\Pennant\Feature;

beforeEach(function (): void {
    User::factory()->create(['email' => 'angler@example.com']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));
});

it('returns account, profile, feature flags and server time in one request', function (): void {
    Feature::define('ar-overlay', fn(string $userId): bool => true);

    $this->getJson('/api/v1/bootstrap', $this->headers)
        ->assertOk()
        ->assertJsonPath('data.account.email', 'angler@example.com')
        ->assertJsonPath('data.account.email_verified', true)
        ->assertJsonPath('data.profile.units.length', 'm')
        ->assertJsonPath('data.features.ar-overlay', true)
        ->assertJsonPath('data.server.api_version', 'v1')
        ->assertJsonStructure(['data' => ['profile' => ['public_id'], 'server' => ['time']]]);
});

it('requires authentication', function (): void {
    $this->getJson('/api/v1/bootstrap')->assertUnauthorized();
});
