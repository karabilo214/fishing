<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\ProviderCircuit;
use Carbon\CarbonImmutable;
use Closure;
use Illuminate\Cache\Repository;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\Repository as Cache;

/**
 * Per-provider circuit breaker in the shared cache.
 *
 * Closed: calls pass and failures are counted within a window. Open: after too many failures
 * the provider is skipped for a cooldown. Half-open: after the cooldown exactly one probe
 * passes; success closes the circuit, failure opens it again.
 */
final readonly class CircuitBreaker implements ProviderCircuit
{
    public function __construct(
        private Cache $cache,
        private int $threshold,
        private int $windowSeconds,
        private int $cooldownSeconds,
    ) {}

    public function allows(string $provider): bool
    {
        $state = $this->state($provider);
        if ($state['open_until'] === null) {
            return true;
        }
        if (self::now() < $state['open_until']) {
            return false;
        }

        // Half-open: only the first caller after the cooldown probes.
        return $this->cache->add($this->key($provider) . ':probe', true, $this->cooldownSeconds);
    }

    public function isOpen(string $provider): bool
    {
        $until = $this->state($provider)['open_until'];

        return $until !== null && self::now() < $until;
    }

    public function success(string $provider): void
    {
        $this->serialize($provider, function () use ($provider): void {
            $until = $this->state($provider)['open_until'];
            // An older in-flight success must not cancel a newly opened cooldown.
            if ($until !== null && self::now() < $until) {
                return;
            }
            $this->cache->forget($this->key($provider));
            $this->cache->forget($this->key($provider) . ':probe');
        });
    }

    public function failure(string $provider): void
    {
        $this->serialize($provider, function () use ($provider): void {
            $now = self::now();
            $state = $this->state($provider);
            if ($state['open_until'] !== null) {
                $state = ['failures' => $this->threshold, 'since' => $now, 'open_until' => $now + $this->cooldownSeconds];
                $this->cache->forget($this->key($provider) . ':probe');
            } else {
                if ($now - $state['since'] > $this->windowSeconds) {
                    $state = ['failures' => 0, 'since' => $now, 'open_until' => null];
                }
                $state['failures']++;
                if ($state['failures'] >= $this->threshold) {
                    $state['open_until'] = $now + $this->cooldownSeconds;
                }
            }
            $this->cache->put($this->key($provider), $state, $this->windowSeconds + $this->cooldownSeconds * 2);
        });
    }

    /** @param Closure(): void $update */
    private function serialize(string $provider, Closure $update): void
    {
        $store = $this->cache instanceof Repository ? $this->cache->getStore() : null;
        if ($store instanceof LockProvider) {
            $store->lock($this->key($provider) . ':state-lock', 5)->block(1, $update);

            return;
        }
        $update();
    }

    /** @return array{failures: int, since: int, open_until: int|null} */
    private function state(string $provider): array
    {
        $state = $this->cache->get($this->key($provider));
        if (! is_array($state) || ! is_int($state['failures'] ?? null) || ! is_int($state['since'] ?? null)) {
            return ['failures' => 0, 'since' => self::now(), 'open_until' => null];
        }
        $until = $state['open_until'] ?? null;

        return ['failures' => $state['failures'], 'since' => $state['since'], 'open_until' => is_int($until) ? $until : null];
    }

    private function key(string $provider): string
    {
        return 'provider:circuit:' . $provider;
    }

    private static function now(): int
    {
        return CarbonImmutable::now()->getTimestamp();
    }
}
