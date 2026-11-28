<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;

it('signs in with email and password', function (): void {
    User::factory()->create(['email' => 'angler@example.com']);

    $this->postJson('/api/v1/auth/login', ['email' => 'Angler@Example.com', 'password' => 'password', 'device' => device()])
        ->assertOk()
        ->assertJsonPath('data.user.email', 'angler@example.com')
        ->assertJsonPath('data.user.email_verified', true);
});

it('answers the same for a wrong password, an unknown email and a Google-only account', function (string $email, string $password): void {
    User::factory()->create(['email' => 'angler@example.com']);
    User::factory()->googleOnly()->create(['email' => 'google@example.com']);

    $this->postJson('/api/v1/auth/login', ['email' => $email, 'password' => $password, 'device' => device()])
        ->assertStatus(401)
        ->assertJsonPath('code', 'auth_invalid_credentials');
})->with([
    'wrong password' => ['angler@example.com', 'wrong-password'],
    'unknown email' => ['nobody@example.com', 'password'],
    'google-only account' => ['google@example.com', 'password'],
]);

it('refuses blocked accounts', function (): void {
    User::factory()->blocked()->create(['email' => 'angler@example.com']);

    $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])
        ->assertForbidden()
        ->assertJsonPath('code', 'auth_account_blocked');
});

it('throttles repeated sign-in attempts', function (): void {
    foreach (range(1, 5) as $attempt) {
        $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'x', 'device' => device()])->assertStatus(401);
    }

    $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'x', 'device' => device()])
        ->assertStatus(429)
        ->assertJsonPath('code', 'too_many_requests');
});
