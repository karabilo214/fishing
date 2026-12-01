<?php

declare(strict_types=1);

namespace App\Shared\Contracts\DataAdmin;

/** One provider with its terms, coverage and recent use. */
final readonly class ProviderStatus
{
    /**
     * @param list<array{country_code: string|null, regional: bool, quality: string|null, data_date: string|null}> $coverage
     * @param array{requests: int, failures: int, skipped: int} $today
     * @param array{requests: int, failures: int, skipped: int} $week last 7 days including today
     */
    public function __construct(
        public string $id,
        public string $kind,
        public string $name,
        public string $licence,
        public string $attribution,
        public bool $commercialUse,
        public ?string $termsUrl,
        public string $costModel,
        public ?string $costNote,
        public bool $enabled,
        public int $priority,
        public ?int $dailyQuota,
        public ?string $endpoint,
        public array $coverage,
        public array $today,
        public array $week,
        public bool $circuitOpen,
    ) {}
}
