<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Resources;

use App\Modules\Weather\Domain\Forecast;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property Forecast $resource
 */
final class ForecastResource extends JsonResource
{
    public function __construct(Forecast $forecast)
    {
        parent::__construct($forecast);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $forecast = $this->resource;
        $current = $forecast->current;
        $change = $forecast->pressureChange;

        return [
            'location' => [
                'latitude' => $forecast->location->latitude,
                'longitude' => $forecast->location->longitude,
                'precision_deg' => 0.01,
            ],
            /** All sources together, for a single attribution line; details per source in `providers`. */
            'provider' => [
                'id' => implode('+', array_map(static fn(ProviderForecast $s): string => $s->provider, $forecast->sources)),
                'licence' => implode(', ', array_unique(array_map(static fn(ProviderForecast $s): string => $s->licence, $forecast->sources))),
                'attribution' => implode('; ', array_map(static fn(ProviderForecast $s): string => $s->attribution, $forecast->sources)),
            ],
            'providers' => array_map(static fn(ProviderForecast $s): array => [
                'id' => $s->provider,
                'licence' => $s->licence,
                'attribution' => $s->attribution,
                'updated_at' => $s->updatedAt->format('Y-m-d\TH:i:s\Z'),
            ], $forecast->sources),
            /** The oldest issue among the sources. */
            'updated_at' => $forecast->updatedAt()->format('Y-m-d\TH:i:s\Z'),
            'current' => $current === null ? null : $this->hour($current),
            /** Pressure change in Pa over the window; null when either end is unknown. */
            'pressure_change_pa' => $change === null ? null : [
                '3h' => $change['3h'] ?? null,
                '6h' => $change['6h'] ?? null,
                '12h' => $change['12h'] ?? null,
                '24h' => $change['24h'] ?? null,
                '48h' => $change['48h'] ?? null,
            ],
            'hours' => array_map($this->hour(...), $forecast->hours),
        ];
    }

    private function hour(WeatherHour $hour): WeatherHourResource
    {
        $time = $hour->time->getTimestamp();

        return new WeatherHourResource($hour, $this->resource->currentHour, $this->resource->hourProviders[$time] ?? null, $this->resource->spread[$time] ?? []);
    }
}
