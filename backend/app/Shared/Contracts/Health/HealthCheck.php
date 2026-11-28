<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Health;

/**
 * A dependency check run by the health endpoint (/up).
 * Register implementations with the container tag HealthCheck::TAG.
 */
interface HealthCheck
{
    public const string TAG = 'health.checks';

    public function name(): string;

    /**
     * Must throw when the dependency is unavailable. Must be fast (well under a second).
     */
    public function check(): void;
}
