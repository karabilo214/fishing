<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use InvalidArgumentException;

/** Experimental open-water mixed layer, shared numerically with Python. Not FLake. */
final readonly class SurfaceHeatBudget
{
    public function __construct(public float $depthM, public float $exchangeCoefficient)
    {
        if (! is_finite($depthM) || $depthM < 0.25 || $depthM > 30
            || ! is_finite($exchangeCoefficient) || $exchangeCoefficient < 0.0001 || $exchangeCoefficient > 0.01) {
            throw new InvalidArgumentException('Invalid thermal model parameters.');
        }
    }

    /** Null at freezing or outside the open-water domain; no invented ice temperature. */
    public function advance(float $temperatureK, ThermalForcing $forcing): ?float
    {
        return $this->assessment($temperatureK, $forcing)->temperatureK;
    }

    /** Preserve the cold limit as a signal, never as an invented subzero water measurement. */
    public function assessment(float $temperatureK, ThermalForcing $forcing): SurfaceTemperaturePrediction
    {
        if (! is_finite($temperatureK) || $temperatureK < 273.15 || $temperatureK > 313.15) {
            throw new InvalidArgumentException('Invalid initial water temperature.');
        }
        for ($i = 0; $i < 288; $i++) {
            $airVapour = $forcing->relativeHumidity * self::vapourPressure($forcing->airTemperatureK);
            $waterVapour = self::vapourPressure($temperatureK);
            $airHumidity = 0.622 * $airVapour / ($forcing->surfacePressurePa - 0.378 * $airVapour);
            $waterHumidity = 0.622 * $waterVapour / ($forcing->surfacePressurePa - 0.378 * $waterVapour);
            $density = $forcing->surfacePressurePa / (287.05 * $forcing->airTemperatureK);
            $exchange = $density * $this->exchangeCoefficient * $forcing->wind10m;
            $flux = 0.93 * $forcing->shortwaveDown
                + 0.97 * ($forcing->longwaveDown - 5.670374419e-8 * $temperatureK ** 4)
                + $exchange * 1005 * ($forcing->airTemperatureK - $temperatureK)
                + $exchange * 2450000 * ($airHumidity - $waterHumidity);
            $temperatureK += $flux * 300 / (4186000 * $this->depthM);
            if ($temperatureK < 273.15 || $temperatureK > 313.15) {
                return new SurfaceTemperaturePrediction(null, 'outside_open_water_domain', $temperatureK < 273.15);
            }
        }

        return new SurfaceTemperaturePrediction($temperatureK, null);
    }

    private static function vapourPressure(float $temperatureK): float
    {
        $c = $temperatureK - 273.15;

        return 611.2 * exp(17.67 * $c / ($c + 243.5));
    }
}
