<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\Notification;

beforeEach(function (): void {
    Notification::fake();
    $this->user = User::factory()->create(['email' => 'angler@example.com']);
});

it('does not reveal whether an email is registered', function (): void {
    $this->postJson('/api/v1/auth/password/forgot', ['email' => 'nobody@example.com'])->assertStatus(202);
    $this->postJson('/api/v1/auth/password/forgot', ['email' => 'angler@example.com'])->assertStatus(202);

    Notification::assertCount(1);
});

it('resets the password with the code and signs out every device', function (): void {
    $old = $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])->json('data');

    $this->postJson('/api/v1/auth/password/forgot', ['email' => 'angler@example.com']);

    $this->postJson('/api/v1/auth/password/reset', [
        'email' => 'angler@example.com',
        'code' => lastCodeSentTo($this->user),
        'password' => 'a brand new password',
    ])->assertNoContent();

    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $old['refresh_token']])->assertUnauthorized();
    $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'password', 'device' => device()])->assertUnauthorized();
    $this->postJson('/api/v1/auth/login', ['email' => 'angler@example.com', 'password' => 'a brand new password', 'device' => device()])->assertOk();
});

it('rejects a wrong code', function (): void {
    $this->postJson('/api/v1/auth/password/forgot', ['email' => 'angler@example.com']);
    $wrong = lastCodeSentTo($this->user) === '000000' ? '111111' : '000000';

    $this->postJson('/api/v1/auth/password/reset', ['email' => 'angler@example.com', 'code' => $wrong, 'password' => 'a brand new password'])
        ->assertStatus(422)
        ->assertJsonPath('code', 'auth_invalid_code');
});
