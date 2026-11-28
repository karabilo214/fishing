<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Application\Data\GoogleIdentity;
use App\Shared\Exceptions\ApiException;

/**
 * Port: verifies a Google Sign-In ID token (signature, issuer, audience, expiry).
 */
interface GoogleIdTokenVerifier
{
    /**
     * @throws ApiException when the token is invalid or Google sign-in is not configured
     */
    public function verify(string $idToken): GoogleIdentity;
}
