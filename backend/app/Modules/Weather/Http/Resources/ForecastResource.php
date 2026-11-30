<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Resources;

use App\Modules\Weather\Domain\Forecast;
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
            'provider' => [
                'id' => $forecast->source->provider,
                'licence' => $forecast->source->licence,
                'attribution' => $forecast->source->attribution,
            ],
            'updated_at' => $forecast->source->updatedAt->format('Y-m-d\TH:i:s\Z'),
            'current' => $current === null ? null : new WeatherHourResource($current, $forecast->currentHour),
            /** Pressure change in Pa over the window; null when either end is unknown. */
            'pressure_change_pa' => $change === null ? null : [
                '3h' => $change['3h'] ?? null,
                '6h' => $change['6h'] ?? null,
                '12h' => $change['12h'] ?? null,
                '24h' => $change['24h'] ?? null,
                '48h' => $change['48h'] ?? null,
            ],
            'hours' => array_map(fn(WeatherHour $hour): WeatherHourResource => new WeatherHourResource($hour, $forecast->currentHour), $forecast->hours),
        ];
    }
}
