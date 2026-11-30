<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Resources;

use App\Modules\Weather\Domain\WeatherHour;
use DateTimeImmutable;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property WeatherHour $resource
 */
final class WeatherHourResource extends JsonResource
{
    public function __construct(WeatherHour $hour, private readonly ?DateTimeImmutable $currentHour = null)
    {
        parent::__construct($hour);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $hour = $this->resource;

        return [
            'time' => $hour->time->format('Y-m-d\TH:i:s\Z'),
            /** Earlier forecast for a past hour, not an observation. */
            'kind' => $this->currentHour !== null && $hour->time < $this->currentHour ? 'earlier_forecast' : 'forecast',
            'air_temperature_k' => $hour->airTemperature,
            'sea_level_pressure_pa' => $hour->seaLevelPressure,
            'wind_speed_m_s' => $hour->windSpeed,
            'wind_gust_m_s' => $hour->windGust,
            'wind_direction_deg' => $hour->windDirection,
            'relative_humidity' => $hour->relativeHumidity,
            'cloud_cover' => $hour->cloudCover,
            'precipitation_next_hour_m' => $hour->precipitationNextHour,
            'thunder_probability' => $hour->thunderProbability,
            'symbol' => $hour->symbol,
        ];
    }
}
