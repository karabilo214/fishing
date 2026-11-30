<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/**
 * One forecast hour in base units (UTC, K, Pa, m/s, degrees, fractions, metres).
 * Every value may be unknown; unknown is never replaced by zero.
 */
final readonly class WeatherHour
{
    public function __construct(
        public DateTimeImmutable $time,
        public ?float $airTemperature,
        public ?float $seaLevelPressure,
        public ?float $windSpeed,
        public ?float $windGust,
        public ?float $windDirection,
        public ?float $relativeHumidity,
        public ?float $cloudCover,
        public ?float $precipitationNextHour,
        public ?float $thunderProbability,
        public ?string $symbol,
    ) {}
}
