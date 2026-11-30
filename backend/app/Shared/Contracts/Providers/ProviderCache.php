<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use Closure;

/**
 * Cache of external data by type, place and time (spec §31, roadmap 2.1.5).
 *
 * TTLs come from configuration per data type; concurrent requests for the same key wait for
 * one fetch instead of all calling the provider.
 */
interface ProviderCache
{
    /**
     * @template T
     * @param string $dataType a configured type, e.g. "forecast", "geometry"
     * @param string $key place and parameters, already rounded by the caller
     * @param Closure(): T $fetch
     * @return T
     */
    public function remember(string $dataType, string $key, Closure $fetch): mixed;
}
