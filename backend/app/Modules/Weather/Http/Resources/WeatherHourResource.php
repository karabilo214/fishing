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
    /** Field names of the domain hour mapped to the API's. */
    private const array FIELDS = [
        'airTemperature' => 'air_temperature_k',
        'seaLevelPressure' => 'sea_level_pressure_pa',
        'windSpeed' => 'wind_speed_m_s',
        'windGust' => 'wind_gust_m_s',
        'windDirection' => 'wind_direction_deg',
        'relativeHumidity' => 'relative_humidity',
        'cloudCover' => 'cloud_cover',
        'precipitationNextHour' => 'precipitation_next_hour_m',
        'thunderProbability' => 'thunder_probability',
    ];

    /**
     * @param list<string>|null $sources providers that gave this hour
     * @param array<string, float> $spread domain field => largest minus smallest
     */
    public function __construct(
        WeatherHour $hour,
        private readonly ?DateTimeImmutable $currentHour = null,
        private readonly ?array $sources = null,
        private readonly array $spread = [],
    ) {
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
            /** @var list<string> Providers whose values were averaged for this hour. */
            'sources' => $this->sources ?? [],
            /**
             * Disagreement between the sources, in the same units as the values (degrees for the
             * direction); only fields known to two or more sources.
             *
             * @var array<string, float>
             */
            'spread' => (object) array_combine(
                array_map(static fn(string $field): string => self::FIELDS[$field] ?? $field, array_keys($this->spread)),
                array_values($this->spread),
            ),
        ];
    }
}
