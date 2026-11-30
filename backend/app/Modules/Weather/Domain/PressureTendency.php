<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;

/**
 * Pressure change over the last 3/6/12/24/48 hours at a moment, from an hourly series.
 * A window is only reported when both ends exist in the series; nothing is interpolated
 * across missing hours.
 */
final class PressureTendency
{
    public const array WINDOWS_HOURS = [3, 6, 12, 24, 48];

    /**
     * @param list<WeatherHour> $hours
     * @return array<string, float|null> keys like "3h"
     */
    public static function at(array $hours, DateTimeImmutable $moment): array
    {
        $byTime = [];
        foreach ($hours as $hour) {
            if ($hour->seaLevelPressure !== null) {
                $byTime[$hour->time->getTimestamp()] = $hour->seaLevelPressure;
            }
        }
        $now = $byTime[$moment->getTimestamp()] ?? null;
        $out = [];
        foreach (self::WINDOWS_HOURS as $window) {
            $before = $byTime[$moment->getTimestamp() - $window * 3600] ?? null;
            $out[$window . 'h'] = $now === null || $before === null ? null : $now - $before;
        }

        return $out;
    }
}
