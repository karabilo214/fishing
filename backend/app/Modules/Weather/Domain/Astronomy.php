<?php

declare(strict_types=1);

namespace App\Modules\Weather\Domain;

use DateTimeImmutable;
use DateTimeZone;

/**
 * Local astronomical calculation (no network): NOAA solar equations and Meeus lunar terms.
 * Accuracy is about a minute for sunrise/sunset between ±60° latitude and about one percent
 * for lunar illumination; polar day/night are reported explicitly. Same formulas as the
 * research engine (`tools/bite_research/discovery/environment.py`).
 */
final class Astronomy
{
    private const float SUN_HORIZON_DEG = -0.833;

    /** @return array<string, mixed> */
    public static function day(DateTimeImmutable $date, float $latitude, float $longitude): array
    {
        $utc = new DateTimeZone('UTC');
        $noon = new DateTimeImmutable($date->format('Y-m-d') . 'T12:00:00', $utc);
        [$sunrise, $sunset, $polar] = self::sunEvents($noon, $latitude, $longitude);
        $moon = self::moonPhase($noon);

        return [
            'date' => $date->format('Y-m-d'),
            'sunrise' => $sunrise?->format('Y-m-d\TH:i:s\Z'),
            'sunset' => $sunset?->format('Y-m-d\TH:i:s\Z'),
            'polar' => $polar,
            'day_length_s' => match ($polar) {
                'polar_day' => 86400.0,
                'polar_night' => 0.0,
                default => $sunrise !== null && $sunset !== null ? (float) ($sunset->getTimestamp() - $sunrise->getTimestamp()) : null,
            },
            'moon_illuminated_fraction' => $moon['illuminated_fraction'],
            'moon_phase' => $moon['phase'],
            'method' => 'local NOAA solar / Meeus lunar approximation',
        ];
    }

    public static function solarElevation(DateTimeImmutable $moment, float $latitude, float $longitude): float
    {
        [$declination, $equationOfTime] = self::solarTerms($moment);
        $utc = $moment->setTimezone(new DateTimeZone('UTC'));
        $minutes = (int) $utc->format('H') * 60 + (int) $utc->format('i') + (int) $utc->format('s') / 60;
        $trueSolar = fmod($minutes + $equationOfTime + 4 * $longitude, 1440.0);
        $hourAngle = $trueSolar / 4 - 180;
        $lat = deg2rad($latitude);
        $cosZenith = sin($lat) * sin($declination) + cos($lat) * cos($declination) * cos(deg2rad($hourAngle));

        return 90 - rad2deg(acos(max(-1.0, min(1.0, $cosZenith))));
    }

    /** @return array{illuminated_fraction: float, phase: string} */
    public static function moonPhase(DateTimeImmutable $moment): array
    {
        $t = (self::julianDay($moment) - 2451545.0) / 36525.0;
        $d = deg2rad(fmod(297.8501921 + 445267.1114034 * $t, 360.0));
        $m = deg2rad(fmod(357.5291092 + 35999.0502909 * $t, 360.0));
        $mp = deg2rad(fmod(134.9633964 + 477198.8675055 * $t, 360.0));
        $phaseAngle = fmod(180 - rad2deg($d) - 6.289 * sin($mp) + 2.100 * sin($m) - 1.274 * sin(2 * $d - $mp)
            - 0.658 * sin(2 * $d) - 0.214 * sin(2 * $mp) - 0.110 * sin($d), 360.0);
        $illuminated = (1 + cos(deg2rad($phaseAngle))) / 2;
        $elongation = fmod(fmod(rad2deg($d), 360.0) + 360.0, 360.0);
        $phase = match (true) {
            $illuminated < 0.03 => 'new_moon',
            $illuminated > 0.97 => 'full_moon',
            $elongation < 180 => $illuminated < 0.5 ? 'waxing_crescent' : 'waxing_gibbous',
            default => $illuminated < 0.5 ? 'waning_crescent' : 'waning_gibbous',
        };

        return ['illuminated_fraction' => $illuminated, 'phase' => $phase];
    }

    /** @return array{?DateTimeImmutable, ?DateTimeImmutable, ?string} */
    private static function sunEvents(DateTimeImmutable $noon, float $latitude, float $longitude): array
    {
        [$declination, $equationOfTime] = self::solarTerms($noon);
        $lat = deg2rad($latitude);
        $cosH = (sin(deg2rad(self::SUN_HORIZON_DEG)) - sin($lat) * sin($declination)) / (cos($lat) * cos($declination));
        if ($cosH <= -1) {
            return [null, null, 'polar_day'];
        }
        if ($cosH >= 1) {
            return [null, null, 'polar_night'];
        }
        $hourAngle = rad2deg(acos($cosH));
        $solarNoonMinutes = 720 - 4 * $longitude - $equationOfTime;
        $midnight = $noon->setTime(0, 0);

        return [
            $midnight->modify(sprintf('%+d seconds', (int) round(($solarNoonMinutes - 4 * $hourAngle) * 60))),
            $midnight->modify(sprintf('%+d seconds', (int) round(($solarNoonMinutes + 4 * $hourAngle) * 60))),
            null,
        ];
    }

    /** @return array{float, float} declination (radians), equation of time (minutes) */
    private static function solarTerms(DateTimeImmutable $moment): array
    {
        $jc = (self::julianDay($moment) - 2451545.0) / 36525.0;
        $meanLong = fmod(280.46646 + $jc * (36000.76983 + $jc * 0.0003032), 360.0);
        $meanAnom = 357.52911 + $jc * (35999.05029 - 0.0001537 * $jc);
        $ecc = 0.016708634 - $jc * (0.000042037 + 0.0000001267 * $jc);
        $m = deg2rad($meanAnom);
        $center = sin($m) * (1.914602 - $jc * (0.004817 + 0.000014 * $jc)) + sin(2 * $m) * (0.019993 - 0.000101 * $jc) + sin(3 * $m) * 0.000289;
        $omega = 125.04 - 1934.136 * $jc;
        $appLong = $meanLong + $center - 0.00569 - 0.00478 * sin(deg2rad($omega));
        $meanObliq = 23 + (26 + (21.448 - $jc * (46.815 + $jc * (0.00059 - $jc * 0.001813))) / 60) / 60;
        $obliq = $meanObliq + 0.00256 * cos(deg2rad($omega));
        $declination = asin(sin(deg2rad($obliq)) * sin(deg2rad($appLong)));
        $y = tan(deg2rad($obliq / 2)) ** 2;
        $l0 = deg2rad($meanLong);
        $equationOfTime = 4 * rad2deg($y * sin(2 * $l0) - 2 * $ecc * sin($m) + 4 * $ecc * $y * sin($m) * cos(2 * $l0)
            - 0.5 * $y * $y * sin(4 * $l0) - 1.25 * $ecc * $ecc * sin(2 * $m));

        return [$declination, $equationOfTime];
    }

    private static function julianDay(DateTimeImmutable $moment): float
    {
        return $moment->getTimestamp() / 86400.0 + 2440587.5;
    }
}
