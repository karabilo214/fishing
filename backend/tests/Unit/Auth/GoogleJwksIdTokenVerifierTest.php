<?php

declare(strict_types=1);

use App\Modules\Auth\Infrastructure\Google\GoogleJwksIdTokenVerifier;
use App\Shared\Exceptions\ApiException;
use Firebase\JWT\JWT;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

uses(TestCase::class);

const CLIENT_ID = 'test-client-id.apps.googleusercontent.com';
const ANDROID_CLIENT_ID = 'android-client-id.apps.googleusercontent.com';

beforeEach(function (): void {
    $key = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
    openssl_pkey_export($key, $privatePem);
    $details = openssl_pkey_get_details($key);

    $this->privateKey = $privatePem;
    $b64 = static fn(string $bin): string => rtrim(strtr(base64_encode($bin), '+/', '-_'), '=');

    Http::fake([GoogleJwksIdTokenVerifier::JWKS_URL => Http::response(
        ['keys' => [[
            'kty' => 'RSA', 'alg' => 'RS256', 'use' => 'sig', 'kid' => 'test-key',
            'n' => $b64($details['rsa']['n']), 'e' => $b64($details['rsa']['e']),
        ]]],
        200,
        ['Cache-Control' => 'public, max-age=600'],
    )]);
    Cache::flush();

    $this->token = fn(array $overrides = [], ?string $privateKey = null): string => JWT::encode([
        'iss' => 'https://accounts.google.com',
        'aud' => CLIENT_ID,
        'azp' => ANDROID_CLIENT_ID,
        'sub' => '1234567890',
        'email' => 'angler@gmail.com',
        'email_verified' => true,
        'iat' => time(),
        'exp' => time() + 3600,
        ...$overrides,
    ], $privateKey ?? $this->privateKey, 'RS256', 'test-key');

    $this->verifier = fn(array $clientIds = [CLIENT_ID], array $androidClientIds = [ANDROID_CLIENT_ID]): GoogleJwksIdTokenVerifier => new GoogleJwksIdTokenVerifier(
        $clientIds,
        app(Illuminate\Http\Client\Factory::class),
        app(Illuminate\Contracts\Cache\Repository::class),
        $androidClientIds,
    );
});

it('accepts a valid token and returns its claims', function (): void {
    $identity = ($this->verifier)()->verify(($this->token)());

    expect($identity->subject)->toBe('1234567890')
        ->and($identity->email)->toBe('angler@gmail.com')
        ->and($identity->emailVerified)->toBeTrue();
});

it('caches the signing keys', function (): void {
    ($this->verifier)()->verify(($this->token)());
    ($this->verifier)()->verify(($this->token)());

    Http::assertSentCount(1);
});

it('rejects invalid tokens', function (array $overrides): void {
    expect(fn() => ($this->verifier)()->verify(($this->token)($overrides)))
        ->toThrow(fn(ApiException $e) => expect($e->errorCode)->toBe('auth_invalid_google_token'));
})->with([
    'foreign audience' => [['aud' => 'someone-else.apps.googleusercontent.com']],
    'foreign issuer' => [['iss' => 'https://evil.example.com']],
    'expired' => [['exp' => time() - 3600, 'iat' => time() - 7200]],
    'missing email' => [['email' => null]],
    'requested by another app' => [['azp' => 'other-app.apps.googleusercontent.com']],
    'no authorised party' => [['azp' => null]],
]);

it('skips the authorised party check when no Android client is configured', function (): void {
    $identity = ($this->verifier)([CLIENT_ID], [])->verify(($this->token)(['azp' => 'anything']));

    expect($identity->subject)->toBe('1234567890');
});

it('rejects a token signed with another key', function (): void {
    $other = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
    openssl_pkey_export($other, $otherPem);

    expect(fn() => ($this->verifier)()->verify(($this->token)([], $otherPem)))
        ->toThrow(ApiException::class);
});

it('reports that Google sign-in is not configured', function (): void {
    expect(fn() => ($this->verifier)([])->verify(($this->token)()))
        ->toThrow(fn(ApiException $e) => expect($e->errorCode)->toBe('auth_google_not_configured'));
});
