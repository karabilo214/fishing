<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

use InvalidArgumentException;

/** Daily interval means in SI units; pressure is at the surface. */
final readonly class ThermalForcing
{
    public function __construct(
        public float $airTemperatureK,
        public float $relativeHumidity,
        public float $wind10m,
        public float $surfacePressurePa,
        public float $shortwaveDown,
        public float $longwaveDown,
    ) {
        foreach ([
            [$airTemperatureK, 193.15, 333.15], [$relativeHumidity, 0, 1],
            [$wind10m, 0, 75], [$surfacePressurePa, 30000, 110000],
            [$shortwaveDown, 0, 1400], [$longwaveDown, 0, 800],
        ] as [$value, $min, $max]) {
            if (! is_finite($value) || $value < $min || $value > $max) {
                throw new InvalidArgumentException('Invalid thermal forcing.');
            }
        }
    }
}
