<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/** Forecast of one provider with its provenance. Hours are sorted ascending by UTC time. */
final readonly class ProviderForecast
{
    /** @param list<WeatherHour> $hours */
    public function __construct(
        public string $provider,
        public string $licence,
        public string $attribution,
        public DateTimeImmutable $updatedAt,
        public ?DateTimeImmutable $expiresAt,
        public array $hours,
    ) {}
}
