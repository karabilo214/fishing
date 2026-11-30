<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\ProviderCache;
use Closure;
use Illuminate\Contracts\Cache\LockProvider;
use Illuminate\Contracts\Cache\LockTimeoutException;
use Illuminate\Contracts\Cache\Repository as Cache;
use InvalidArgumentException;

/**
 * Cache of external data by type and key with configured TTLs (roadmap 2.1.5).
 *
 * A miss takes a short lock on the key, so concurrent requests for the same data wait for
 * one fetch and then read its result instead of calling the provider again. If the lock
 * cannot be obtained in time the request fetches on its own rather than failing.
 */
final readonly class CachedProviderData implements ProviderCache
{
    /** @param array<string, int> $ttls */
    public function __construct(
        private Cache $cache,
        private array $ttls,
        private int $lockSeconds,
        private int $waitSeconds,
    ) {}

    public function remember(string $dataType, string $key, Closure $fetch): mixed
    {
        $ttl = $this->ttls[$dataType] ?? throw new InvalidArgumentException("No cache TTL for {$dataType}.");
        $cacheKey = 'provider:data:' . $dataType . ':' . $key;
        $hit = $this->cache->get($cacheKey);
        if (is_array($hit) && array_key_exists('value', $hit)) {
            return $hit['value'];
        }
        $store = $this->cache->getStore();
        if (! $store instanceof LockProvider) {
            return $this->fetch($cacheKey, $ttl, $fetch);
        }
        $lock = $store->lock($cacheKey . ':lock', $this->lockSeconds);
        try {
            $lock->block($this->waitSeconds);
        } catch (LockTimeoutException) {
            return $this->fetch($cacheKey, $ttl, $fetch);
        }
        try {
            $hit = $this->cache->get($cacheKey);

            return is_array($hit) && array_key_exists('value', $hit) ? $hit['value'] : $this->fetch($cacheKey, $ttl, $fetch);
        } finally {
            $lock->release();
        }
    }

    private function fetch(string $cacheKey, int $ttl, Closure $fetch): mixed
    {
        $value = $fetch();
        // Wrapped so that a legitimately null result is cached as well.
        $this->cache->put($cacheKey, ['value' => $value], $ttl);

        return $value;
    }
}
