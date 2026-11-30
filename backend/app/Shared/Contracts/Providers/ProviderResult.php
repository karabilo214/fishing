<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/**
 * @template T
 */
final readonly class ProviderResult
{
    /** @param T $value */
    public function __construct(public mixed $value, public ProviderDefinition $provider) {}
}
