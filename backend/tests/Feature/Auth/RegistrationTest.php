<?php

declare(strict_types=1);

use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Infrastructure\Notifications\OneTimeCodeNotification;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Notification;

beforeEach(function (): void {
    Notification::fake();
});

it('registers an account, signs the device in and e-mails a verification code', function (): void {
    Event::fake([UserRegistered::class]);

    $response = $this->postJson('/api/v1/auth/register', [
        'email' => '  Angler@Example.COM ',
        'password' => 'correct horse battery',
        'locale' => 'de',
        'device' => device(),
    ]);

    $response->assertCreated()
        ->assertJsonPath('data.token_type', 'Bearer')
        ->assertJsonPath('data.user.email', 'angler@example.com')
        ->assertJsonPath('data.user.email_verified', false)
        ->assertJsonPath('data.user.locale', 'de')
        ->assertJsonStructure(['data' => ['access_token', 'access_token_expires_at', 'refresh_token', 'refresh_token_expires_at', 'device_id']]);

    $user = User::query()->sole();

    expect($user->email)->toBe('angler@example.com')
        ->and($user->hasVerifiedEmail())->toBeFalse()
        ->and($user->devices()->count())->toBe(1);

    Notification::assertSentTo($user, OneTimeCodeNotification::class, fn(OneTimeCodeNotification $n): bool => preg_match('/^\d{6}$/', $n->code) === 1);
    Event::assertDispatched(UserRegistered::class, fn(UserRegistered $e): bool => $e->userId === $user->id && $e->locale === 'de');
});

it('rejects an email that is already registered, case-insensitively', function (): void {
    User::factory()->create(['email' => 'angler@example.com']);

    $this->postJson('/api/v1/auth/register', ['email' => 'ANGLER@example.com', 'password' => 'correct horse battery', 'device' => device()])
        ->assertStatus(422)
        ->assertJsonPath('code', 'validation_failed')
        ->assertJsonStructure(['errors' => ['email']]);
});

it('validates the request', function (array $payload, string $field): void {
    $this->postJson('/api/v1/auth/register', $payload)
        ->assertStatus(422)
        ->assertJsonStructure(['errors' => [$field]]);
})->with([
    'short password' => [['email' => 'a@example.com', 'password' => 'short', 'device' => device()], 'password'],
    'bad email' => [['email' => 'not-an-email', 'password' => 'correct horse battery', 'device' => device()], 'email'],
    'unsupported locale' => [['email' => 'a@example.com', 'password' => 'correct horse battery', 'locale' => 'fr', 'device' => device()], 'locale'],
    'missing device' => [['email' => 'a@example.com', 'password' => 'correct horse battery'], 'device'],
    'unsupported platform' => [['email' => 'a@example.com', 'password' => 'correct horse battery', 'device' => ['name' => 'X', 'platform' => 'ios']], 'device.platform'],
]);

it('rejects passwords known from data breaches', function (): void {
    config(['auth.mobile.check_breached_passwords' => true]);
    // HIBP range API: suffix of SHA-1("correct horse battery") with a high breach count.
    $sha1 = strtoupper(sha1('correct horse battery'));
    Http::fake(['api.pwnedpasswords.com/*' => Http::response(substr($sha1, 5) . ':1234')]);

    $this->postJson('/api/v1/auth/register', ['email' => 'a@example.com', 'password' => 'correct horse battery', 'device' => device()])
        ->assertStatus(422)
        ->assertJsonStructure(['errors' => ['password']]);
});
