<?php

declare(strict_types=1);

namespace App\Modules\Auth\Infrastructure\Google;

use App\Modules\Auth\Application\Data\GoogleIdentity;
use App\Modules\Auth\Application\GoogleIdTokenVerifier;
use App\Modules\Auth\Domain\AuthErrorCode;
use Firebase\JWT\JWK;
use Firebase\JWT\JWT;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Http\Client\Factory as Http;
use Throwable;

/**
 * Verifies Google ID tokens locally against Google's published signing keys (JWKS):
 * signature, issuer, audience (Web client), authorised party (Android client), expiry.
 * Keys are cached according to Google's Cache-Control header.
 *
 * @see https://developers.google.com/identity/sign-in/android/backend-auth
 */
final readonly class GoogleJwksIdTokenVerifier implements GoogleIdTokenVerifier
{
    public const string JWKS_URL = 'https://www.googleapis.com/oauth2/v3/certs';

    private const array ISSUERS = ['https://accounts.google.com', 'accounts.google.com'];

    private const string CACHE_KEY = 'auth:google:jwks';

    /**
     * @param  list<string>  $clientIds  accepted audiences (Web OAuth client used as serverClientId)
     * @param  list<string>  $androidClientIds  accepted authorised parties; empty disables the check
     */
    public function __construct(
        private array $clientIds,
        private Http $http,
        private Cache $cache,
        private array $androidClientIds = [],
    ) {}

    public function verify(string $idToken): GoogleIdentity
    {
        if ($this->clientIds === []) {
            throw AuthErrorCode::GoogleNotConfigured->exception();
        }

        try {
            JWT::$leeway = 60;
            $claims = (array) JWT::decode($idToken, JWK::parseKeySet($this->keys()));
        } catch (Throwable) {
            throw AuthErrorCode::InvalidGoogleToken->exception();
        }

        $issuer = $claims['iss'] ?? null;
        $audience = $claims['aud'] ?? null;
        $subject = $claims['sub'] ?? null;
        $email = $claims['email'] ?? null;

        if (! in_array($issuer, self::ISSUERS, true)
            || ! in_array($audience, $this->clientIds, true)
            || ! is_string($subject) || $subject === ''
            || ! is_string($email) || $email === '') {
            throw AuthErrorCode::InvalidGoogleToken->exception();
        }

        // The token must have been requested by our Android app, not by another app using our Web client ID.
        if ($this->androidClientIds !== [] && ! in_array($claims['azp'] ?? null, $this->androidClientIds, true)) {
            throw AuthErrorCode::InvalidGoogleToken->exception();
        }

        $verified = $claims['email_verified'] ?? false;

        return new GoogleIdentity($subject, $email, $verified === true || $verified === 'true');
    }

    /**
     * @return array<string, mixed>
     */
    private function keys(): array
    {
        $cached = $this->cache->get(self::CACHE_KEY);

        if (is_array($cached)) {
            /** @var array<string, mixed> $cached */
            return $cached;
        }

        $response = $this->http->timeout(5)->retry(2, 200)->get(self::JWKS_URL)->throw();

        /** @var array<string, mixed> $keys */
        $keys = $response->json();

        $maxAge = preg_match('/max-age=(\d+)/', $response->header('Cache-Control'), $matches) === 1
            ? (int) $matches[1]
            : 3600;

        $this->cache->put(self::CACHE_KEY, $keys, $maxAge);

        return $keys;
    }
}
