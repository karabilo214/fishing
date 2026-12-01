<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Modules\Weather\Domain\Coordinates;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use DateTimeImmutable;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Database\ConnectionInterface;
use Throwable;

/**
 * Keeps the original values of every provider (spec §4: "save the original values and the
 * discrepancies") for the next 48 hours of each forecast issue.
 *
 * Rows are per provider, 0.1° cell (~10 km), forecast hour and issue hour, so the same issue
 * is stored once however many users ask; they carry no user and no exact position. Storage
 * never breaks a forecast: a failure is reported and the response goes on.
 */
final readonly class WeatherSamples
{
    public const int HORIZON_HOURS = 48;

    public const int RETENTION_DAYS = 30;

    public function __construct(private ConnectionInterface $db, private Cache $cache) {}

    /** @param array<int, int> $rejected number of rejected values per hour timestamp */
    public function store(Coordinates $at, ProviderForecast $forecast, array $rejected, DateTimeImmutable $now): void
    {
        $cell = sprintf('%.1f,%.1f', round($at->latitude, 1), round($at->longitude, 1));
        $issued = intdiv($forecast->updatedAt->getTimestamp(), 3600) * 3600;
        $marker = 'weather:sampled:' . $forecast->provider . ':' . $cell . ':' . $issued;
        if ($this->cache->has($marker)) {
            return;
        }
        $from = intdiv($now->getTimestamp(), 3600) * 3600;
        $until = $from + self::HORIZON_HOURS * 3600;
        $rows = [];
        foreach ($forecast->hours as $hour) {
            $time = $hour->time->getTimestamp();
            if ($time < $from || $time > $until) {
                continue;
            }
            $rows[] = [
                'provider_id' => $forecast->provider,
                'cell' => $cell,
                'valid_time' => gmdate('Y-m-d H:i:s', $time) . '+00',
                'issued_at' => gmdate('Y-m-d H:i:s', $issued) . '+00',
                'lead_hours' => max(-32768, min(32767, intdiv($time - $issued, 3600))),
                'values' => json_encode(self::values($hour), JSON_THROW_ON_ERROR),
                'rejected' => $rejected[$time] ?? 0,
            ];
        }
        if ($rows === []) {
            return;
        }
        try {
            $this->db->table('weather_source_samples')->insertOrIgnore($rows);
            $this->cache->put($marker, true, (self::HORIZON_HOURS + 1) * 3600);
        } catch (Throwable $error) {
            report($error);
        }
    }

    public function prune(DateTimeImmutable $now): int
    {
        return $this->db->table('weather_source_samples')
            ->where('valid_time', '<', $now->modify('-' . self::RETENTION_DAYS . ' days')->format('Y-m-d H:i:sP'))
            ->delete();
    }

    /** @return array<string, float|string> known values only, with the API's field names */
    private static function values(WeatherHour $hour): array
    {
        return array_filter([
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
        ], static fn(float|string|null $v): bool => $v !== null);
    }
}
