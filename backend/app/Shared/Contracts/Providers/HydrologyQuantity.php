<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

enum HydrologyQuantity: string
{
    case WaterTemperature = 'water_temperature';
    case WaterLevel = 'water_level';
    case Discharge = 'discharge';
}
