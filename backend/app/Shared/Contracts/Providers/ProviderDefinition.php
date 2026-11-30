<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

/** A registry entry as adapters see it: identity, rights and call limits. */
final readonly class ProviderDefinition
{
    public function __construct(
        public string $id,
        public ProviderKind $kind,
        public string $licence,
        public string $attribution,
        public bool $commercialUse,
        public int $priority,
        public float $timeoutSeconds,
        public int $maxAttempts,
        public ?int $dailyQuota,
    ) {}
}
