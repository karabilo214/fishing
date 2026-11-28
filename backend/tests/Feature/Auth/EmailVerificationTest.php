<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\Notification;
use Illuminate\Support\Facades\Route;

beforeEach(function (): void {
    Notification::fake();

    Route::middleware(['api', 'auth:sanctum', 'account.active'])->get('api/v1/_test/business', fn() => ['ok' => true]);

    $this->session = $this->postJson('/api/v1/auth/register', [
        'email' => 'angler@example.com',
        'password' => 'correct horse battery',
        'device' => device(),
    ])->json('data');
    $this->user = User::query()->sole();
    $this->headers = bearer($this->session['access_token']);
});

it('blocks business endpoints until the email is verified', function (): void {
    $this->getJson('/api/v1/_test/business', $this->headers)
        ->assertForbidden()
        ->assertJsonPath('code', 'auth_email_not_verified');
});

it('verifies the email with the code and unlocks the account', function (): void {
    $this->postJson('/api/v1/auth/email/verify', ['code' => lastCodeSentTo($this->user)], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.email_verified', true);

    $this->getJson('/api/v1/_test/business', $this->headers)->assertOk();
});

it('rejects a wrong code and locks the code after too many attempts', function (): void {
    $code = lastCodeSentTo($this->user);
    $wrong = $code === '000000' ? '111111' : '000000';

    foreach (range(1, 5) as $attempt) {
        $this->postJson('/api/v1/auth/email/verify', ['code' => $wrong], $this->headers)
            ->assertStatus(422)
            ->assertJsonPath('code', 'auth_invalid_code');
    }

    // Even the right code no longer works: a new one must be requested.
    $this->postJson('/api/v1/auth/email/verify', ['code' => $code], $this->headers)
        ->assertStatus(429)
        ->assertJsonPath('code', 'auth_code_attempts_exceeded');

    expect($this->user->fresh()?->hasVerifiedEmail())->toBeFalse();
});

it('rejects an expired code', function (): void {
    $code = lastCodeSentTo($this->user);

    $this->travel(16)->minutes();

    $this->postJson('/api/v1/auth/email/verify', ['code' => $code], $this->headers)
        ->assertStatus(422)
        ->assertJsonPath('code', 'auth_invalid_code');
});

it('invalidates the previous code when a new one is sent', function (): void {
    $old = lastCodeSentTo($this->user);

    $this->postJson('/api/v1/auth/email/resend', [], $this->headers)->assertStatus(202);
    $new = lastCodeSentTo($this->user);

    if ($old !== $new) {
        $this->postJson('/api/v1/auth/email/verify', ['code' => $old], $this->headers)->assertStatus(422);
    }

    $this->postJson('/api/v1/auth/email/verify', ['code' => $new], $this->headers)->assertOk();
});

it('refuses to resend a code for a verified address', function (): void {
    $this->postJson('/api/v1/auth/email/verify', ['code' => lastCodeSentTo($this->user)], $this->headers);

    $this->postJson('/api/v1/auth/email/resend', [], $this->headers)
        ->assertStatus(409)
        ->assertJsonPath('code', 'auth_email_already_verified');
});
