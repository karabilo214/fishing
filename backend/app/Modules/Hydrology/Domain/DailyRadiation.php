<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use DateTimeImmutable;
use InvalidArgumentException;

/** FAO-56 eq. 21/36/39/50, estimated radiation, not a local sensor reading. */
final class DailyRadiation
{
    /** @return array{float, float} shortwave down and longwave down, W/m² */
    public static function estimate(DateTimeImmutable $day, float $latitude, float $meanC, float $minC, float $maxC, float $humidity): array
    {
        foreach ([$latitude, $meanC, $minC, $maxC, $humidity] as $value) {
            if (! is_finite($value)) {
                throw new InvalidArgumentException('Invalid daily radiation input.');
            }
        }
        if (abs($latitude) > 90 || $minC < -80 || $maxC > 60 || $minC > $meanC || $meanC > $maxC || $humidity < 0 || $humidity > 1) {
            throw new InvalidArgumentException('Invalid daily radiation domain.');
        }
        $j = (int) $day->format('z') + 1;
        $phi = deg2rad($latitude);
        $dr = 1 + 0.033 * cos(2 * M_PI * $j / 365);
        $decl = 0.409 * sin(2 * M_PI * $j / 365 - 1.39);
        $sunset = acos(max(-1, min(1, -tan($phi) * tan($decl))));
        $ra = max(0, 24 * 60 / M_PI * 0.0820 * $dr * ($sunset * sin($phi) * sin($decl) + cos($phi) * cos($decl) * sin($sunset)));
        // Elevation unknown: sea-level clear-sky transmittance is an assumption.
        $clear = 0.75 * $ra;
        if ($clear < 0.01) {
            throw new InvalidArgumentException('Polar-night radiation unsupported.');
        }
        $short = min($clear, 0.16 * sqrt($maxC - $minC) * $ra);
        $ratio = max(0.3, min(1, $short / $clear));
        $vapourKpa = $humidity * (self::saturation($minC) + self::saturation($maxC)) / 2;
        $humidityFactor = 0.34 - 0.14 * sqrt($vapourKpa);
        if ($humidityFactor < 0) {
            throw new InvalidArgumentException('Outside FAO radiation humidity domain.');
        }
        $outgoing = 4.903e-9 * (($maxC + 273.15) ** 4 + ($minC + 273.15) ** 4) / 2
            * $humidityFactor * (1.35 * $ratio - 0.35);

        return [$short * 1e6 / 86400, 5.670374419e-8 * ($meanC + 273.15) ** 4 - $outgoing * 1e6 / 86400];
    }

    private static function saturation(float $c): float
    {
        return 0.6108 * exp(17.27 * $c / ($c + 237.3));
    }
}
