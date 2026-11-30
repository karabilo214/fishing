<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/** Normalised forecast for a place: current hour, pressure dynamics and hourly series. */
final readonly class Forecast
{
    /**
     * @param array<string, float|null> $pressureChange keys "3h".."48h", Pa
     * @param list<WeatherHour> $hours
     */
    public function __construct(
        public Coordinates $location,
        public ProviderForecast $source,
        public ?WeatherHour $current,
        public ?array $pressureChange,
        public array $hours,
        public DateTimeImmutable $currentHour,
    ) {}
}
