<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use DateTimeImmutable;
use InvalidArgumentException;

/** Rolling cold start with explicitly forecast (persistent) recent forcing. */
final readonly class SurfaceTemperatureModel
{
    public const string VERSION = 'surface-temperature-rolling/v2';

    public const int HISTORY_DAYS = 30;

    public const int DELAY_DAYS = 7;

    public function __construct(private SurfaceHeatBudget $budget, private float $biasCorrectionK, private float $energyWeight = 1.0, private float $airMemoryDays = 4.0)
    {
        if (! is_finite($biasCorrectionK) || abs($biasCorrectionK) > 20 || ! is_finite($energyWeight) || $energyWeight < 0 || $energyWeight > 1
            || ! is_finite($airMemoryDays) || $airMemoryDays < 1 || $airMemoryDays > 28) {
            throw new InvalidArgumentException('Invalid surface temperature model.');
        }
    }

    /** @param array<string, ThermalForcing> $weather UTC date => daily means */
    public function predict(array $weather, DateTimeImmutable $target): SurfaceTemperaturePrediction
    {
        $day = $target->modify('-30 days');
        $lastAvailable = $target->modify('-8 days')->format('Y-m-d');
        // A cold limit must not hide missing inputs elsewhere in the required history.
        for ($i = 1; $i <= self::HISTORY_DAYS; $i++) {
            $key = min($target->modify('-' . $i . ' days')->format('Y-m-d'), $lastAvailable);
            if (!isset($weather[$key])) {
                return new SurfaceTemperaturePrediction(null, 'missing_forcing');
            }
        }
        $state = 283.15;
        $airState = 283.15;
        for ($i = 0; $i < self::HISTORY_DAYS; $i++) {
            $key = min($day->format('Y-m-d'), $lastAvailable);
            $forcing = $weather[$key] ?? null;
            if ($forcing === null) {
                return new SurfaceTemperaturePrediction(null, 'missing_forcing');
            }
            $step = $this->budget->assessment($state, $forcing);
            if ($step->temperatureK === null) {
                return $step;
            }
            $state = $step->temperatureK;
            $airState += (1 - exp(-1 / $this->airMemoryDays)) * ($forcing->airTemperatureK - $airState);
            $day = $day->modify('+1 day');
        }
        $corrected = $this->energyWeight * $state + (1 - $this->energyWeight) * $airState + $this->biasCorrectionK;

        return $corrected >= 273.15 && $corrected <= 313.15
            ? new SurfaceTemperaturePrediction($corrected, null)
            : new SurfaceTemperaturePrediction(null, 'outside_open_water_domain', is_finite($corrected) && $corrected < 273.15);
    }
}
