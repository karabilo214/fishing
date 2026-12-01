<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

final readonly class SurfaceTemperatureAssessment
{
    public function __construct(
        public SurfaceTemperaturePrediction $prediction,
        public string $date,
        public string $weatherLastDate,
        public SurfaceTemperatureProfile|RiverTemperatureProfile $profile,
    ) {}
}
