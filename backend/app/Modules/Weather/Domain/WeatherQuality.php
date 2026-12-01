<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

/**
 * Plausibility check of one provider hour in base units.
 *
 * A value outside physically possible limits is a provider fault, not weather: it becomes
 * unknown (null) and is reported, it is never clamped or replaced by a neighbour.
 */
final class WeatherQuality
{
    /** Inclusive limits per field (world records with a margin). */
    public const array LIMITS = [
        'airTemperature' => [183.0, 333.0],
        'seaLevelPressure' => [87_000.0, 108_500.0],
        'windSpeed' => [0.0, 75.0],
        'windGust' => [0.0, 115.0],
        'windDirection' => [0.0, 360.0],
        'relativeHumidity' => [0.0, 1.05],
        'cloudCover' => [0.0, 1.0],
        'precipitationNextHour' => [0.0, 0.4],
        'thunderProbability' => [0.0, 1.0],
    ];

    /**
     * @return array{0: WeatherHour, 1: list<string>} checked hour and the rejected field names
     */
    public static function check(WeatherHour $hour): array
    {
        $rejected = [];
        $checked = new WeatherHour(
            $hour->time,
            self::valid('airTemperature', $hour->airTemperature, $rejected),
            self::valid('seaLevelPressure', $hour->seaLevelPressure, $rejected),
            self::valid('windSpeed', $hour->windSpeed, $rejected),
            self::valid('windGust', $hour->windGust, $rejected),
            self::valid('windDirection', $hour->windDirection, $rejected),
            self::valid('relativeHumidity', $hour->relativeHumidity, $rejected),
            self::valid('cloudCover', $hour->cloudCover, $rejected),
            self::valid('precipitationNextHour', $hour->precipitationNextHour, $rejected),
            self::valid('thunderProbability', $hour->thunderProbability, $rejected),
            $hour->symbol,
        );

        return [$rejected === [] ? $hour : $checked, $rejected];
    }

    /** @param list<string> $rejected */
    private static function valid(string $field, ?float $value, array &$rejected): ?float
    {
        if ($value === null) {
            return null;
        }
        [$min, $max] = self::LIMITS[$field];
        if (! is_finite($value) || $value < $min || $value > $max) {
            $rejected[] = $field;

            return null;
        }

        return $value;
    }

    /**
     * @return array{0: ProviderForecast, 1: array<int, int>} checked forecast and the number of rejected values per hour timestamp
     */
    public static function checkForecast(ProviderForecast $forecast): array
    {
        $hours = [];
        $rejected = [];
        foreach ($forecast->hours as $hour) {
            [$checked, $fields] = self::check($hour);
            $hours[] = $checked;
            if ($fields !== []) {
                $rejected[$hour->time->getTimestamp()] = count($fields);
            }
        }

        return [
            new ProviderForecast($forecast->provider, $forecast->licence, $forecast->attribution, $forecast->updatedAt, $forecast->expiresAt, $hours),
            $rejected,
        ];
    }
}
