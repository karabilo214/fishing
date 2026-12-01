<?php

declare(strict_types=1);

namespace App\Modules\Ai\Domain\Generation;

use InvalidArgumentException;

/** Explicit server configuration. No automatic provider/model selection or tariff policy. */
final readonly class FallbackPolicy
{
    public function __construct(
        public string $primaryVersion,
        public ?string $fallbackVersion,
        public int $attemptTimeoutSeconds,
        public int $totalTimeoutSeconds,
    ) {
        if (! preg_match('/^[a-zA-Z0-9][a-zA-Z0-9._:\/-]{0,127}$/D', $primaryVersion)
            || ($fallbackVersion !== null && (! preg_match('/^[a-zA-Z0-9][a-zA-Z0-9._:\/-]{0,127}$/D', $fallbackVersion) || $fallbackVersion === $primaryVersion))
            || $attemptTimeoutSeconds < 1 || $attemptTimeoutSeconds > $totalTimeoutSeconds
            || $totalTimeoutSeconds > 45) {
            throw new InvalidArgumentException('Invalid AI fallback policy.');
        }
    }
}
