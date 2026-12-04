<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Domain;

final readonly class SurfaceTemperaturePrediction
{
    public function __construct(public ?float $temperatureK, public ?string $reason, public bool $freezingPossible = false) {}
}
