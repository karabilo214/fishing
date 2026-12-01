<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/** Normalised forecast for a place: current hour, pressure dynamics and hourly series. */
final readonly class Forecast
{
    /**
     * @param non-empty-list<ProviderForecast> $sources providers that delivered, in registry order
     * @param array<string, float|null> $pressureChange keys "3h".."48h", Pa
     * @param list<WeatherHour> $hours averaged over the sources that know each hour
     * @param array<int, list<string>> $hourProviders provider ids per hour timestamp
     * @param array<int, array<string, float>> $spread disagreement per hour timestamp: field => largest minus smallest
     */
    public function __construct(
        public Coordinates $location,
        public array $sources,
        public ?WeatherHour $current,
        public ?array $pressureChange,
        public array $hours,
        public DateTimeImmutable $currentHour,
        public array $hourProviders = [],
        public array $spread = [],
    ) {}

    /** The oldest issue among the sources: the blend is no fresher than that. */
    public function updatedAt(): DateTimeImmutable
    {
        $oldest = $this->sources[0]->updatedAt;
        foreach ($this->sources as $source) {
            if ($source->updatedAt < $oldest) {
                $oldest = $source->updatedAt;
            }
        }

        return $oldest;
    }
}
