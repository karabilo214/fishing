<?php

declare(strict_types=1);

use App\Modules\Auth\Application\Data\GoogleIdentity;
use App\Modules\Auth\Application\GoogleIdTokenVerifier;
use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\Event;

/**
 * Binds a verifier that accepts "valid-token" with the given claims.
 */
function fakeGoogle(string $email = 'angler@gmail.com', bool $verified = true, string $subject = 'google-sub-1'): void
{
    app()->instance(GoogleIdTokenVerifier::class, new class ($email, $verified, $subject) implements GoogleIdTokenVerifier {
        public function __construct(private string $email, private bool $verified, private string $subject) {}

        public function verify(string $idToken): GoogleIdentity
        {
            if ($idToken !== 'valid-token') {
                throw AuthErrorCode::InvalidGoogleToken->exception();
            }

            return new GoogleIdentity($this->subject, $this->email, $this->verified);
        }
    });
}

function googleLogin(object $test, string $token = 'valid-token'): Illuminate\Testing\TestResponse
{
    return $test->postJson('/api/v1/auth/google', ['id_token' => $token, 'locale' => 'ru', 'device' => device()]);
}

it('creates a verified account without a password for a new Google user', function (): void {
    Event::fake([UserRegistered::class]);
    fakeGoogle();

    googleLogin($this)->assertOk()
        ->assertJsonPath('data.user.email', 'angler@gmail.com')
        ->assertJsonPath('data.user.email_verified', true)
        ->assertJsonPath('data.user.has_password', false)
        ->assertJsonPath('data.user.locale', 'ru');

    Event::assertDispatched(UserRegistered::class);
});

it('signs a returning Google user into the same account', function (): void {
    fakeGoogle();

    $first = googleLogin($this)->json('data.user.id');
    $second = googleLogin($this)->json('data.user.id');

    expect($second)->toBe($first)->and(User::query()->count())->toBe(1);
});

it('links Google to an existing verified account and keeps its password', function (): void {
    $user = User::factory()->create(['email' => 'angler@gmail.com']);
    fakeGoogle();

    googleLogin($this)->assertOk()->assertJsonPath('data.user.id', $user->id);

    expect($user->identities()->count())->toBe(1);
    $this->postJson('/api/v1/auth/login', ['email' => 'angler@gmail.com', 'password' => 'password', 'device' => device()])->assertOk();
});

it('takes over an unverified account safely: removes the unproven password and its sessions', function (): void {
    $squatter = User::factory()->unverified()->create(['email' => 'angler@gmail.com']);
    $squatterSession = $this->postJson('/api/v1/auth/login', ['email' => 'angler@gmail.com', 'password' => 'password', 'device' => device()])->json('data');
    fakeGoogle();

    googleLogin($this)->assertOk()
        ->assertJsonPath('data.user.id', $squatter->id)
        ->assertJsonPath('data.user.email_verified', true)
        ->assertJsonPath('data.user.has_password', false);

    $this->postJson('/api/v1/auth/token/refresh', ['refresh_token' => $squatterSession['refresh_token']])->assertUnauthorized();
    $this->postJson('/api/v1/auth/login', ['email' => 'angler@gmail.com', 'password' => 'password', 'device' => device()])->assertUnauthorized();
});

it('rejects Google accounts with an unverified email', function (): void {
    fakeGoogle(verified: false);

    googleLogin($this)->assertUnauthorized()->assertJsonPath('code', 'auth_invalid_google_token');
    expect(User::query()->count())->toBe(0);
});

it('rejects an invalid token', function (): void {
    fakeGoogle();

    googleLogin($this, 'forged-token')->assertUnauthorized()->assertJsonPath('code', 'auth_invalid_google_token');
});

it('refuses blocked accounts', function (): void {
    User::factory()->blocked()->create(['email' => 'angler@gmail.com']);
    fakeGoogle();

    googleLogin($this)->assertForbidden()->assertJsonPath('code', 'auth_account_blocked');
});
