<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Health;

use App\Shared\Contracts\Health\HealthCheck;
use Illuminate\Contracts\Container\Container;
use Illuminate\Foundation\Events\DiagnosingHealth;
use Illuminate\Support\Facades\Log;
use RuntimeException;
use Throwable;

/**
 * Listener for the framework health route (/up): fails the route if any dependency is down.
 * The failing check is logged; the response itself never reveals infrastructure details.
 */
final readonly class RunHealthChecks
{
    public function __construct(private Container $container) {}

    public function handle(DiagnosingHealth $event): void
    {
        /** @var iterable<HealthCheck> $checks */
        $checks = $this->container->tagged(HealthCheck::TAG);

        foreach ($checks as $check) {
            try {
                $check->check();
            } catch (Throwable $e) {
                Log::error('Health check failed', ['check' => $check->name(), 'exception' => $e]);

                throw new RuntimeException("Health check [{$check->name()}] failed.", 0, $e);
            }
        }
    }
}
