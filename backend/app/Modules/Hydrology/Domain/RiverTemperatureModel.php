<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use DateTimeImmutable;
use InvalidArgumentException;

/** Empirical stream response, not a resolved advection or groundwater model. */
final readonly class RiverTemperatureModel
{
    public const array FEATURES = [
        'air_ema_1d_c', 'air_ema_3d_c', 'air_ema_7d_c', 'air_ema_14d_c', 'air_ema_30d_c',
        'minimum_ema_7d_c', 'maximum_ema_7d_c', 'humidity_mean_7d', 'wind_mean_7d_m_s',
        'pressure_mean_7d_100kpa', 'season_sin_latitude', 'season_cos_latitude',
    ];

    /** @param array<string, list<float>> $weather */
    public function predict(array $weather, DateTimeImmutable $target, float $latitude, RiverTemperatureProfile $profile): SurfaceTemperaturePrediction
    {
        $features = $this->features($weather, $target, $latitude);
        if ($features === null) {
            return new SurfaceTemperaturePrediction(null, 'missing_forcing');
        }
        $parameters = $profile->parameters;
        $value = (float) $parameters['coefficients'][0];
        foreach ($features as $i => $signal) {
            $value += $parameters['coefficients'][$i + 1] * ($signal - $parameters['center'][$i]) / $parameters['scale'][$i];
        }
        return is_finite($value) && $value >= 0 && $value <= 40
            ? new SurfaceTemperaturePrediction($value + 273.15, null)
            : new SurfaceTemperaturePrediction(null, 'outside_open_water_domain', is_finite($value) && $value < 0);
    }

    /** @param array<string, list<float>> $weather
     * @return list<float>|null
     */
    public function features(array $weather, DateTimeImmutable $target, float $latitude): ?array
    {
        if (! is_finite($latitude) || abs($latitude) > 90) {
            throw new InvalidArgumentException('Invalid river latitude.');
        }
        $cutoff = $target->modify('-4 days');
        $history = [];
        for ($delta = 30; $delta >= 1; $delta--) {
            $day = $target->modify('-' . $delta . ' days');
            $values = $weather[min($day, $cutoff)->format('Y-m-d')] ?? null;
            if ($values === null) {
                return null;
            }
            if (count($values) !== 6) {
                throw new InvalidArgumentException('Invalid river forcing.');
            }
            foreach ($values as $value) {
                if (! is_finite($value)) {
                    throw new InvalidArgumentException('Invalid river forcing.');
                }
            }
            $history[] = $values;
        }
        $ema = [...array_fill(0, 5, $history[0][0] - 273.15), $history[0][1] - 273.15, $history[0][2] - 273.15];
        foreach ($history as $values) {
            foreach ([1, 3, 7, 14, 30, 7, 7] as $i => $tau) {
                $signal = $values[$i < 5 ? 0 : $i - 4] - 273.15;
                $ema[$i] += (1 - exp(-1 / $tau)) * ($signal - $ema[$i]);
            }
        }
        $recent = array_slice($history, -7);
        $phase = 2 * M_PI * (int) $target->format('z') / 365.25;
        return [...$ema,
            array_sum(array_column($recent, 3)) / 7,
            array_sum(array_column($recent, 4)) / 7,
            array_sum(array_column($recent, 5)) / 7 / 100000,
            sin($phase) * $latitude / 90,
            cos($phase) * $latitude / 90,
        ];
    }
}
