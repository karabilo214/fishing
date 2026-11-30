<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use Closure;

/**
 * Calls external providers through the registry (roadmap 2.1.3–2.1.4).
 *
 * Candidates covering the point are tried by coverage and priority; a provider with an open
 * circuit or an exhausted daily quota is skipped, transient failures are retried a bounded
 * number of times, and the next provider is used as a fallback. Every attempt is journaled
 * without coordinates.
 */
interface ProviderCalls
{
    /**
     * @template T
     * @param Closure(ProviderDefinition): T $call invoked with the chosen provider
     * @param list<string>|null $only restrict to these provider ids (e.g. adapters present)
     * @return ProviderResult<T>
     * @throws ProviderUnavailable when no provider could deliver
     */
    public function call(ProviderKind $kind, GeoPoint $at, string $operation, Closure $call, ?array $only = null): ProviderResult;
}
