<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application\Data;

/**
 * Verified claims of a Google ID token.
 */
final readonly class GoogleIdentity
{
    public function __construct(
        public string $subject,
        public string $email,
        public bool $emailVerified,
    ) {}
}
