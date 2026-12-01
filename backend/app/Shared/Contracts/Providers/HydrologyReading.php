<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use DateTimeImmutable;

/**
 * One hydrological value in SI units (K, m, m³/s). `observed` separates station observations
 * from model forecasts. Air temperature is never substituted for water temperature;
 * documented thermal models may use atmospheric inputs (ADR-0028).
 */
final readonly class HydrologyReading
{
    public function __construct(
        public HydrologyQuantity $quantity,
        public float $value,
        public DateTimeImmutable $at,
        public bool $observed,
        public ?string $station,
    ) {}
}
